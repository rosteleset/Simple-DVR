package agent

import (
	"bufio"
	"context"
	"net"
	"os"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

type ResourceMonitor struct {
	configPath string
	mu         sync.RWMutex
	snapshot   ResourceSnapshot
	lastCPU    cpuCounters
}

type ResourceSnapshot struct {
	SampledAt        string       `json:"sampledAt,omitempty"`
	CPU              CPUSnapshot  `json:"cpu"`
	Memory           MemoryInfo   `json:"memory"`
	Process          ProcessInfo  `json:"process"`
	Disks            []DiskInfo   `json:"disks,omitempty"`
	Warnings         []string     `json:"warnings,omitempty"`
	NetworkInterface []IfaceBrief `json:"networkInterfaces,omitempty"`
}

type CPUSnapshot struct {
	Cores          int     `json:"cores"`
	SystemPercent  float64 `json:"systemPercent,omitempty"`
	ProcessPercent float64 `json:"processPercent,omitempty"`
	Load1          float64 `json:"load1,omitempty"`
	Load5          float64 `json:"load5,omitempty"`
	Load15         float64 `json:"load15,omitempty"`
}

type MemoryInfo struct {
	TotalBytes     uint64  `json:"totalBytes,omitempty"`
	AvailableBytes uint64  `json:"availableBytes,omitempty"`
	UsedBytes      uint64  `json:"usedBytes,omitempty"`
	UsedPercent    float64 `json:"usedPercent,omitempty"`
}

type ProcessInfo struct {
	RSSBytes        uint64 `json:"rssBytes,omitempty"`
	VirtualBytes    uint64 `json:"virtualBytes,omitempty"`
	Threads         int    `json:"threads,omitempty"`
	Goroutines      int    `json:"goroutines"`
	RuntimeAlloc    uint64 `json:"runtimeAlloc"`
	RuntimeSys      uint64 `json:"runtimeSys"`
	RuntimeHeap     uint64 `json:"runtimeHeap"`
	MediaSessions   int    `json:"mediaSessions"`
	ONVIFCollectors int    `json:"onvifCollectors"`
}

type DiskInfo struct {
	Path           string  `json:"path"`
	TotalBytes     uint64  `json:"totalBytes,omitempty"`
	FreeBytes      uint64  `json:"freeBytes,omitempty"`
	AvailableBytes uint64  `json:"availableBytes,omitempty"`
	UsedBytes      uint64  `json:"usedBytes,omitempty"`
	UsedPercent    float64 `json:"usedPercent,omitempty"`
}

type IfaceBrief struct {
	Name      string `json:"name"`
	Up        bool   `json:"up"`
	Loopback  bool   `json:"loopback"`
	Addresses int    `json:"addresses"`
}

type cpuCounters struct {
	total     uint64
	idle      uint64
	process   uint64
	timestamp time.Time
	valid     bool
}

func NewResourceMonitor(configPath string) *ResourceMonitor {
	return &ResourceMonitor{configPath: configPath}
}

func (m *ResourceMonitor) Run(ctx context.Context, agent *Agent) {
	m.Sample(agent)
	ticker := time.NewTicker(5 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			m.Sample(agent)
		}
	}
}

func (m *ResourceMonitor) Snapshot() ResourceSnapshot {
	m.mu.RLock()
	defer m.mu.RUnlock()
	return m.snapshot
}

func (m *ResourceMonitor) Sample(agent *Agent) {
	snapshot := ResourceSnapshot{
		SampledAt:        nowUTC(),
		CPU:              cpuSnapshot(&m.lastCPU),
		Memory:           memoryInfo(),
		Process:          processInfo(agent),
		Disks:            diskSnapshots(m.configPath),
		NetworkInterface: interfaceBriefs(),
	}
	snapshot.Warnings = resourceWarnings(snapshot)

	m.mu.Lock()
	m.snapshot = snapshot
	m.mu.Unlock()
}

func cpuSnapshot(last *cpuCounters) CPUSnapshot {
	current := readCPUCounters()
	out := CPUSnapshot{Cores: runtime.NumCPU()}
	out.Load1, out.Load5, out.Load15 = readLoadAvg()
	if current.valid && last.valid && current.total > last.total {
		totalDelta := current.total - last.total
		idleDelta := current.idle - last.idle
		processDelta := current.process - last.process
		out.SystemPercent = percent(float64(totalDelta-idleDelta), float64(totalDelta))
		out.ProcessPercent = percent(float64(processDelta)*float64(runtime.NumCPU()), float64(totalDelta))
	}
	if current.valid {
		*last = current
	}
	return out
}

func readCPUCounters() cpuCounters {
	total, idle, ok := readSystemCPU()
	process, processOK := readProcessCPU()
	return cpuCounters{
		total:     total,
		idle:      idle,
		process:   process,
		timestamp: time.Now(),
		valid:     ok && processOK,
	}
}

func readSystemCPU() (uint64, uint64, bool) {
	data, err := os.ReadFile("/proc/stat")
	if err != nil {
		return 0, 0, false
	}
	scanner := bufio.NewScanner(strings.NewReader(string(data)))
	if !scanner.Scan() {
		return 0, 0, false
	}
	fields := strings.Fields(scanner.Text())
	if len(fields) < 5 || fields[0] != "cpu" {
		return 0, 0, false
	}
	values := make([]uint64, 0, len(fields)-1)
	for _, field := range fields[1:] {
		value, err := strconv.ParseUint(field, 10, 64)
		if err != nil {
			return 0, 0, false
		}
		values = append(values, value)
	}
	total := uint64(0)
	for _, value := range values {
		total += value
	}
	idle := values[3]
	if len(values) > 4 {
		idle += values[4]
	}
	return total, idle, true
}

func readProcessCPU() (uint64, bool) {
	data, err := os.ReadFile("/proc/self/stat")
	if err != nil {
		return 0, false
	}
	raw := string(data)
	idx := strings.LastIndex(raw, ")")
	if idx < 0 || idx+2 >= len(raw) {
		return 0, false
	}
	fields := strings.Fields(raw[idx+2:])
	if len(fields) < 13 {
		return 0, false
	}
	utime, err1 := strconv.ParseUint(fields[11], 10, 64)
	stime, err2 := strconv.ParseUint(fields[12], 10, 64)
	if err1 != nil || err2 != nil {
		return 0, false
	}
	return utime + stime, true
}

func readLoadAvg() (float64, float64, float64) {
	data, err := os.ReadFile("/proc/loadavg")
	if err != nil {
		return 0, 0, 0
	}
	fields := strings.Fields(string(data))
	if len(fields) < 3 {
		return 0, 0, 0
	}
	return parseFloat(fields[0]), parseFloat(fields[1]), parseFloat(fields[2])
}

func memoryInfo() MemoryInfo {
	values := readMemInfo()
	total := values["MemTotal"] * 1024
	available := values["MemAvailable"] * 1024
	if available == 0 {
		available = (values["MemFree"] + values["Buffers"] + values["Cached"]) * 1024
	}
	used := uint64(0)
	if total > available {
		used = total - available
	}
	return MemoryInfo{
		TotalBytes:     total,
		AvailableBytes: available,
		UsedBytes:      used,
		UsedPercent:    percent(float64(used), float64(total)),
	}
}

func readMemInfo() map[string]uint64 {
	data, err := os.ReadFile("/proc/meminfo")
	if err != nil {
		return map[string]uint64{}
	}
	values := map[string]uint64{}
	scanner := bufio.NewScanner(strings.NewReader(string(data)))
	for scanner.Scan() {
		fields := strings.Fields(scanner.Text())
		if len(fields) < 2 {
			continue
		}
		key := strings.TrimSuffix(fields[0], ":")
		value, err := strconv.ParseUint(fields[1], 10, 64)
		if err == nil {
			values[key] = value
		}
	}
	return values
}

func processInfo(agent *Agent) ProcessInfo {
	var mem runtime.MemStats
	runtime.ReadMemStats(&mem)
	rss, virt, threads := readProcessMemory()
	media := 0
	for _, session := range agent.media.Status() {
		if session.Running {
			media++
		}
	}
	onvif := 0
	for _, session := range agent.onvif.Status() {
		if session.Running {
			onvif++
		}
	}
	return ProcessInfo{
		RSSBytes:        rss,
		VirtualBytes:    virt,
		Threads:         threads,
		Goroutines:      runtime.NumGoroutine(),
		RuntimeAlloc:    mem.Alloc,
		RuntimeSys:      mem.Sys,
		RuntimeHeap:     mem.HeapAlloc,
		MediaSessions:   media,
		ONVIFCollectors: onvif,
	}
}

func readProcessMemory() (uint64, uint64, int) {
	data, err := os.ReadFile("/proc/self/status")
	if err != nil {
		return 0, 0, 0
	}
	var rss, virt uint64
	var threads int
	scanner := bufio.NewScanner(strings.NewReader(string(data)))
	for scanner.Scan() {
		line := scanner.Text()
		fields := strings.Fields(line)
		if len(fields) < 2 {
			continue
		}
		switch strings.TrimSuffix(fields[0], ":") {
		case "VmRSS":
			rss = parseUint(fields[1]) * 1024
		case "VmSize":
			virt = parseUint(fields[1]) * 1024
		case "Threads":
			threads = int(parseUint(fields[1]))
		}
	}
	return rss, virt, threads
}

func diskSnapshots(configPath string) []DiskInfo {
	paths := uniquePaths([]string{"/", filepath.Dir(configPath)})
	out := make([]DiskInfo, 0, len(paths))
	for _, path := range paths {
		if info, ok := diskInfo(path); ok {
			out = append(out, info)
		}
	}
	return out
}

func diskInfo(path string) (DiskInfo, bool) {
	var stat syscall.Statfs_t
	if err := syscall.Statfs(path, &stat); err != nil {
		return DiskInfo{Path: path}, false
	}
	blockSize := uint64(stat.Bsize)
	total := stat.Blocks * blockSize
	free := stat.Bfree * blockSize
	available := stat.Bavail * blockSize
	used := uint64(0)
	if total > free {
		used = total - free
	}
	return DiskInfo{
		Path:           path,
		TotalBytes:     total,
		FreeBytes:      free,
		AvailableBytes: available,
		UsedBytes:      used,
		UsedPercent:    percent(float64(used), float64(total)),
	}, true
}

func interfaceBriefs() []IfaceBrief {
	interfaces, err := os.ReadDir("/sys/class/net")
	if err != nil {
		return nil
	}
	out := make([]IfaceBrief, 0, len(interfaces))
	for _, item := range interfaces {
		name := item.Name()
		if name == "" {
			continue
		}
		addressCount := 0
		if iface, err := netInterfaceByName(name); err == nil {
			addressCount = iface
		}
		state := strings.TrimSpace(readStringFile(filepath.Join("/sys/class/net", name, "operstate")))
		out = append(out, IfaceBrief{
			Name:      name,
			Up:        state == "up",
			Loopback:  name == "lo",
			Addresses: addressCount,
		})
	}
	return out
}

func netInterfaceByName(name string) (int, error) {
	iface, err := net.InterfaceByName(name)
	if err != nil {
		return 0, err
	}
	addrs, err := iface.Addrs()
	if err != nil {
		return 0, err
	}
	return len(addrs), nil
}

func resourceWarnings(snapshot ResourceSnapshot) []string {
	var warnings []string
	if snapshot.Memory.UsedPercent >= 90 {
		warnings = append(warnings, "memory_critical")
	} else if snapshot.Memory.UsedPercent >= 80 {
		warnings = append(warnings, "memory_high")
	}
	for _, disk := range snapshot.Disks {
		if disk.UsedPercent >= 95 {
			warnings = append(warnings, "disk_critical:"+disk.Path)
		} else if disk.UsedPercent >= 85 {
			warnings = append(warnings, "disk_high:"+disk.Path)
		}
	}
	if snapshot.CPU.Load1 > 0 && snapshot.CPU.Cores > 0 && snapshot.CPU.Load1 > float64(snapshot.CPU.Cores)*1.5 {
		warnings = append(warnings, "load_high")
	}
	return warnings
}

func uniquePaths(paths []string) []string {
	seen := map[string]bool{}
	out := []string{}
	for _, path := range paths {
		if path == "" || seen[path] {
			continue
		}
		seen[path] = true
		out = append(out, path)
	}
	return out
}

func readStringFile(path string) string {
	data, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	return string(data)
}

func parseUint(raw string) uint64 {
	value, _ := strconv.ParseUint(strings.TrimSpace(raw), 10, 64)
	return value
}

func parseFloat(raw string) float64 {
	value, _ := strconv.ParseFloat(strings.TrimSpace(raw), 64)
	return value
}

func percent(value float64, total float64) float64 {
	if total <= 0 {
		return 0
	}
	return value / total * 100
}
