# План диагностики пиков Ingest CPU

Цель: понять, почему при переходе от примерно 900 пишущих потоков к примерно 950 доступным/пишущим потокам Ingest CPU начинает выдавать пики выше 30-35% и иногда переводит сервер в плохой режим.

Текущая рабочая гипотеза: проблема не в encode/decode и не в archive write hotpath. Основной рост CPU виден в `inputRead`, то есть вокруг FFmpeg/libavformat `av_read_frame` для RTSP/H264 потоков. Нужно разделить причины: FFmpeg demux/input cost, kernel/network pressure, системный порог по fd/syscalls или overhead от большого числа native threads.

## 1. Зафиксировать baseline

Снять два режима:

- стабильный режим около 900 пишущих потоков;
- плохой режим около 950 реально доступных/пишущих потоков.

Собирать каждые 30 секунд минимум 15 минут:

- `running streams`;
- host CPU;
- `packets/sec`;
- `inputReadCpuMs/s`;
- `inputReadCpuMs/packet`;
- `packetProcessCpuMs/packet`;
- `directOutputWriteCpuMs/packet`;
- top streams по `inputReadCpu`;
- группировку по `resolution/fps/codec`;
- uptime/restart counters.

Критерий проблемы: CPU растёт не пропорционально `packets/sec`, а через рост `inputReadCpu/pkt`.

## 2. Добавить недостающую диагностику в ingest profile

Добавить дешёвый instrumentation без тяжёлых операций:

- `packetBytesPerSecond`;
- `avgPacketBytes`;
- buckets по packet size;
- `inputReadCpuMsPerMB`;
- `packetProcessCpuMsPerMB`;
- video `codec/width/height/fps/bitRate` прямо в stream row;
- summary/grouping по `resolution/fps`.

Цель: понять, дорого ли читать пакет сам по себе, или дорого читать мегабайт, и какие профили камер дают основной вклад.

## 3. Проверить fd/select/poll threshold

В хорошем и плохом режиме проверить:

```bash
PID=...
ls /proc/$PID/fd | wc -l
ls /proc/$PID/fd | sort -n | tail -20
cat /proc/$PID/limits | grep "open files"
```

Снять короткий syscall sample на 20-30 секунд:

```bash
strace -f -c -p $PID
```

При необходимости точечно:

```bash
strace -f -ttT -p $PID \
  -e trace=select,pselect6,poll,ppoll,epoll_wait,read,recvfrom,futex
```

Ищем:

- `select()` / `pselect6()`;
- много `poll/ppoll/epoll_wait` с нулевыми или очень маленькими timeout;
- частые `EAGAIN`;
- резкий рост syscall rate;
- много маленьких `read/recvfrom`.

Если при плохом режиме syscall rate резко растёт, это сильный кандидат.

## 4. Проверить scheduler/thread pressure

В хорошем и плохом режиме снять:

```bash
pidstat -wt -p $PID 1
perf stat -p $PID \
  -e task-clock,context-switches,cpu-migrations,page-faults,cycles,instructions,cache-misses \
  -- sleep 30
```

Сравнить:

- context switches/sec;
- cpu migrations/sec;
- cache misses;
- IPC.

Если при переходе к примерно 950 потокам резко растут context switches, migrations или cache misses, проблема не только в FFmpeg, а в модели нагрузки с почти тысячей native ingest threads.

## 5. Проверить network/softirq/socket pressure

В хорошем и плохом режиме снять:

```bash
mpstat -P ALL 1
sar -n DEV,TCP,ETCP 1
nstat -az
netstat -s
cat /proc/softirqs
ethtool -S <iface> | egrep 'drop|err|miss|timeout|buffer'
```

Смотреть:

- TCP retransmits;
- receive buffer errors;
- NIC drops/errors;
- softirq/ksoftirqd;
- перекос IRQ по ядрам.

Если эти показатели растут вместе с `inputReadCpu`, дальше проверять socket buffers и RTSP/TCP behavior.

### Проверенное live-наблюдение: irqbalance

На `sesamedvr-node1` 2026-06-08 включение `irqbalance` не закрыло CPU gate
полностью, но улучшило ровность после стабилизации нагрузки. До проверки i40e
TxRx IRQ были закреплены широкими масками на одном наборе CPU, RPS был
выключен. После установки и запуска `irqbalance` сервис перераспределил
сетевые IRQ по отдельным CPU внутри выбранной NUMA/IRQ области, и 10-минутный
срез при `1017` desired-on / примерно `962-964` реально пишущих потоках дал
средний CPU около `37.6%` с редкими короткими выбросами выше `50%`.

Операционный вывод:

- на production-узлах с сотнями RTSP/TCP ingest-потоков `irqbalance` должен
  быть установлен, включён и активен;
- `irqbalance` следует считать стабилизирующим OS-level tuning, а не
  самостоятельным исправлением native ingest hotpath;
- если пики остаются после стабилизации IRQ, следующий A/B нужно делать вокруг
  FFmpeg input options, socket buffers, start/reconnect waves и per-thread CPU.

## 6. Эксперимент с FFmpeg input options

Делать только после пунктов 1-5 и сначала на небольшой группе тяжёлых камер.

Кандидаты для A/B проверки:

- `buffer_size`;
- `recv_buffer_size`;
- `tcp_nodelay`;
- `max_delay`;
- `fflags=nobuffer` или, наоборот, отказ от low-latency поведения, если оно включено где-то неявно.

Мерить до/после:

- `readCpu/pkt`;
- `readCpu/MB`;
- packet rate;
- reconnects;
- latency;
- стабильность HLS/archive output.

## 7. Изоляция тяжёлых камер

Если top streams повторяются:

- взять 10-20 самых дорогих по `inputReadCpu/MB` или `inputReadCpu/pkt`;
- временно выключить только их или включить отдельной пачкой;
- проверить, меняется ли общий CPU линейно или эти камеры переводят систему в другой режим.

Важно искать не просто камеру, которая сама потребляет много CPU, а камеру или группу камер, после включения которой вся система переходит в плохой режим.

## 8. Если подтвердится thread/scheduler bottleneck

Проверять архитектурные варианты:

- ограничить одновременное чтение/пробуждение native ingest threads;
- сгладить start/reconnect waves;
- уменьшить количество OS threads;
- рассмотреть event-driven модель чтения для части ingest path.

## 9. Если подтвердится FFmpeg/socket bottleneck

Практические направления:

- подобрать input buffer/socket options;
- ввести разные input profiles для тяжёлых камер;
- сделать TCP/UDP A/B тест на контролируемой пачке;
- лимитировать или отдельно обрабатывать камеры с pathological `readCpu/pkt` / `readCpu/MB`.

## Первый практический порядок работ

1. Снять baseline в хорошем и плохом режимах через текущий diagnostic API.
2. Добавить packet-byte метрики и codec/resolution/fps поля прямо в `ingest_profile`.
3. Снять короткие syscall/perf/network срезы в хорошем и плохом режимах.
4. По результатам выбрать: FFmpeg input options, scheduler/thread model или network tuning.
