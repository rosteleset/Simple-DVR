package agent

import (
	"net"
	"os"
	"runtime"
	"time"
)

type DiagnosticsBundle struct {
	Version   string            `json:"version"`
	Generated string            `json:"generated"`
	Hostname  string            `json:"hostname,omitempty"`
	Runtime   RuntimeDiagnostic `json:"runtime"`
	Config    PublicConfig      `json:"config"`
	Status    map[string]any    `json:"status"`
	Resources ResourceSnapshot  `json:"resources"`
	Network   []InterfaceInfo   `json:"network"`
	Logs      []string          `json:"logs"`
}

type RuntimeDiagnostic struct {
	GOOS       string `json:"goos"`
	GOARCH     string `json:"goarch"`
	GoVersion  string `json:"goVersion"`
	Goroutines int    `json:"goroutines"`
}

type InterfaceInfo struct {
	Name         string   `json:"name"`
	HardwareAddr string   `json:"hardwareAddr,omitempty"`
	Flags        []string `json:"flags"`
	Addresses    []string `json:"addresses"`
}

func (a *Agent) Diagnostics() DiagnosticsBundle {
	hostname, _ := os.Hostname()
	return DiagnosticsBundle{
		Version: Version,
		Generated: time.Now().
			UTC().
			Format(time.RFC3339),
		Hostname: hostname,
		Runtime: RuntimeDiagnostic{
			GOOS:       runtime.GOOS,
			GOARCH:     runtime.GOARCH,
			GoVersion:  runtime.Version(),
			Goroutines: runtime.NumGoroutine(),
		},
		Config:    a.Config().Public(),
		Status:    a.StatusSnapshot(true),
		Resources: a.resources.Snapshot(),
		Network:   networkInterfaces(),
		Logs:      a.logs.Lines(500),
	}
}

func networkInterfaces() []InterfaceInfo {
	interfaces, err := net.Interfaces()
	if err != nil {
		return nil
	}
	out := make([]InterfaceInfo, 0, len(interfaces))
	for _, item := range interfaces {
		addresses := []string{}
		if addrs, err := item.Addrs(); err == nil {
			for _, addr := range addrs {
				addresses = append(addresses, addr.String())
			}
		}
		out = append(out, InterfaceInfo{
			Name:         item.Name,
			HardwareAddr: item.HardwareAddr.String(),
			Flags:        interfaceFlags(item.Flags),
			Addresses:    addresses,
		})
	}
	return out
}

func interfaceFlags(flags net.Flags) []string {
	out := []string{}
	if flags&net.FlagUp != 0 {
		out = append(out, "up")
	}
	if flags&net.FlagBroadcast != 0 {
		out = append(out, "broadcast")
	}
	if flags&net.FlagLoopback != 0 {
		out = append(out, "loopback")
	}
	if flags&net.FlagPointToPoint != 0 {
		out = append(out, "point_to_point")
	}
	if flags&net.FlagMulticast != 0 {
		out = append(out, "multicast")
	}
	if flags&net.FlagRunning != 0 {
		out = append(out, "running")
	}
	return out
}
