# NMTSat F´ Component Types

F´ links are pinned to **v4.2.2** (`nmtsat-fprime/lib/fprime`), also readable
offline under `lib/fprime/docs/`.

## Component kinds

| Kind | Thread | Queue |
|------|--------|-------|
| **Passive** | runs on the caller's thread | no |
| **Queued** | drains on a borrowed thread | yes |
| **Active** | owns one | yes |

Components dont each other directly. A component invokes an **output
port** and the topology wires it to an **input port** of another component. The
input port's kind decides which thread the handler runs on:

| Port kind | Handler runs on | Protection |
|-----------|-----------------|------------|
| `sync` | the caller's thread | none |
| `guarded` | the caller's thread | component-wide mutex |
| `async` | the component's own thread or a borrowed one | queue serializes |


*F´:* [ports/components/topologies][fp-ports-comps] · [state
machines][fp-sm] (dispatch example) · [commands, events, channels,
params][fp-cmd-evt]

---

## Subsystem managers

| Component | Kind | Notes |
|-----------|------|-------|
| Mode manager | Queued | Different modes Pre-deploy, Normal, Safe, etc. Requests arrive from several threads (ground command, EPS low battery, radio timeout, ADCS tumble, HK over-temp) and decisions are periodic. No managers of managers, so this just publishes a state that others can read. |
| ADCS manager | Queued | Owns the passive ADCS sensors and actuators and runs the control loop on the 10 Hz group. |
| System manager | Queued | A control plane for system. Owns instrument control, health, and hardware recovery (fault detect → power-cycle rail → re-init). Ticked at some frequency, suggest 1Hz. |

**Why queued and not active.** Every call these managers make downward is
bounded so none of them can block, so none of them needs a thread. The gain 
isnt the saved threads, its that `Svc::Health` pinging a *queued* manager 
proves their tick chains are alive, where pinging an *active* one proves only 
that the one thread is draining its queue.

Make one of these active only when a device genuinely needs a long transaction,
and even then prefer an active *driver* for that one device. Put the thread
where the blocking is, not one level up. The star tracker is one of the only 
components in this design that can earns a thread on compute rather than I/O.

*F´:* [app-manager-driver][fp-amd] (this layering) ·
[manager-worker][fp-manager-worker] · [health checking][fp-health-pattern] ·
[`Svc::Health`][sdd-health] · [`Svc::Ping`][sdd-ping] · [`Svc::Sched`][sdd-sched]

---

## Deploy controller

The burnwire deploys are one queued controller, not many passive components.

| Component | Kind | Notes |
|-----------|------|-------|
| Deploy controller | Queued | Single controller for all burnwire channels. Runs on the a rate group. |

| Channel | Notes |
|---------|-------|
| Solar panel deploy | Burnwire. Irreversible. |
| UHF antenna deploy (TBD) | Burnwire, Irreversible. |
| VLF antenna deploy | Burnwire, Irreversible. |
| VHF beacon antenna / search coil boom deploy (TBD) | Burnwire, Irreversible with Shared boom. |

**Why queued, not passive:**

Similar logic with the subsystem managers.
- **Fails closed.** Burn command arrives on the CmdDispatcher thread,
  the burn timer advances on the rate-group thread. Same state, two threads.
  Queued serializes both onto one borrowed thread, a single-threaded state
  access with no mutex. And if the rate group dies, a FIRE only *enqueues*. It never
  dispatches, so a GPIO can't be latched high with no timer left alive to lower
  it. A passive design would fail **open**. Makes sense to design a fail closed.
- **Health-visible.** `Svc::Health` can only ping a component that has a queue,
  so multiple passive components would be unpingable.
- **Cross-deploy interlock.** A manager means theres one place to enforce 
  "never fire two burnwires at once" because all channels share one thread and 
  one state machine.
- **CPU-cheap.** The burn is a state machine: each tick reads the clock, checks
  the deadline, advances state. We're not using up unnecessary threads or sleeping
  for multiple seconds at a time.

**Rate: Make sure not too slow.** The tick period is the quantization error
on every deadline in the burn state machine. At 0.1 Hz a 3-second burn can be
overrun by 10 s. At 10 Hz its only 100 ms.

*F´:* [rate group][fp-rate-group-pattern] ·
[`Svc::ActiveRateGroup`][sdd-activerategroup] ·
[`Svc::CmdDispatcher`][sdd-cmddisp] · [`Svc::CmdSequencer`][sdd-cmdsequencer]
(campaign as data) · [state machines][fp-sm] (burn FSM in FPP)

---

## Power and housekeeping

| Component | Kind | Notes |
|-----------|------|-------|
| EPS | Passive | Low rate (~1 KB/s). Rate-group driven telemetry reads plus load switching on demand. Used for manager-mediated instrument power-cycle recovery. |
| HK monitor | Passive | Ticked by the slow HK rate group. Reads all HK channels and stamps a last-good time per channel. Its job is tracking freshness, so that a sensor can be marked as stale and begin the process for hardware recovery. A temperature sensor cannot be pinged by Health, but we can manage with this. |
| Thermal / various (TBD) | Passive | Distributed sensors, low rate, polled on the slow HK group. list does not exist yet. |

*F´:* [rate group][fp-rate-group-pattern] ·
[`Svc::SystemResources`][sdd-sysres] (CPU/mem/uptime, already exists)

---

## Payload

Control is passive and cheap and runs on the payload manager's
borrowed thread. IO is handled differently, look at Buffers note below

| Component | Kind | Notes |
|-----------|------|-------|
| VLF receiver | Passive + data plane | E-field component of the VLF measurement, ~100 KB/s. |
| Search coil magnetometer | Passive + data plane | B-field component, ~100 KB/s. |
| Beacon transmitter | Passive | Write, very low rate (<1 KB/s). Must not transmit in PRE-DEPLOY mode. |

Optics out of draft for now.

### Buffers and the data plane

Bulk data in F´ moves as `Fw::Buffer`, which is a pointer and a size, not the
bytes. Passing a 100 KB buffer between components costs what passing a status
code costs, because you are enqueuing a descriptor.

**Backpressure is the part that bites.** `Svc::BufferManager` is a fixed pool
with no dynamic allocation after init. A consumer slower than its producer does
not merely fall behind: buffers stop being returned, the pool drains, and the
producer is forced to drop samples or stall. 

Open: whether science leaves via data products (structured, catalogued) or as
plain files. Records have to be declared either way.

*F´:* [buffer pools][fp-buffer-pool] · [memory allocation][fp-mem-alloc] ·
[data products][fp-dp] / [how-to][fp-dp-howto] ·
[`Svc::DpManager`][sdd-dpmanager] · [`Svc::DpWriter`][sdd-dpwriter] ·
[`Svc::BufferManager`][sdd-buffermanager]

---

## Radio

| Component | Kind | Notes |
|-----------|------|-------|
| Link / X-UHF radio | Active | >10 MB/s, blocking I/O. |

Active for two reasons. Its liveness must be independent of the rest of the
system. If the tick chain dies, the one thing that must still work is the path
that lets ground through GDS fix it. Its also the most sensitive trust boundary 
on the spacecraft: uplink command validation belongs here, before anything reaches 
the deframer.

*F´:* [implement a radio manager][fp-radio-howto] ·
[communication adapter interface][fp-cai] (the contract a radio must meet) ·
[custom framing][fp-framing] · [`Svc::ComStub`][sdd-comstub] ·
[`Svc::ComQueue`][sdd-comqueue] · [ground interface][fp-ground-if]

---

## ADCS

**This design assumes ADCS lives in our software**, not in an ADCS unit. If
that assumption changes, the six components below collapse into a single bus
client and the ADCS manager becomes a thin wrapper.

All passive, all polled by the ADCS manager on its borrowed thread.

| Component | Kind | Notes |
|-----------|------|-------|
| Navigation magnetometer | Passive | B-field vector for attitude determination. Low rate. |
| Gyroscope | Passive | Angular rate. Low rate. |
| Sun sensor | Passive | Coarse sun vector. Low rate. |
| Magnetorquer | Passive | Write. Command/loop-driven actuator. |
| Reaction wheel (×3) | Passive | Read/write. Command/loop-driven. |
| Star tracker | **Active** | Heavy compute. A star-pattern matching system has data-dependent runtime, which must not run on a borrowed rate-group thread. If on COTS, this turns into a passive components for controls. |

*F´:* [app-manager-driver][fp-amd] (manager owns the sensors, sensors own the
bus) · [develop a device driver][fp-driver-howto]

---

## Navigation

| Component | Kind | Notes |
|-----------|------|-------|
| GPS receiver | Passive | Low rate (~1 KB/s). |

---

## Drivers

Change if needed. Just boilderplate if not using Linux.

| Component | Kind | Notes |
|-----------|------|-------|
| GPIO driver | Passive | Implements `DiscreteWrite` / `DiscreteRead`. |
| ADC driver | Passive | Implements `AnalogRead`. |
| Bus driver | Passive | Implements `BusXfer`. Wraps whatever the inter-board transport turns out to be. |
| Watchdog driver | Passive | What `Svc::Health` strokes. Hardware backstop for software. |

On Linux these map onto existing F´ drivers: [`Drv::LinuxGpioDriver`][drv-gpio],
[`Drv::LinuxI2cDriver`][drv-i2c], [`Drv::LinuxSpiDriver`][drv-spi],
[`Drv::LinuxUartDriver`][sdd-linuxuart].

*F´:* [develop a device driver][fp-driver-howto] · [porting guide][fp-porting] ·
[supported platforms][fp-platforms] · [`Svc::WatchDog`][sdd-watchdog] port ·
[bare metal][fp-baremetal]

---

## F´ framework components

Provided by the framework rather than written by us. Names link to each
component's SDD. Most arrive as [subtopologies][fp-subtopologies] rather than
hand-instantiated: `CdhCore`, `ComFprime`, `FileHandling`, `DataProducts`.

**Command and sequencing**

| Component | Kind | Role |
|-----------|------|------|
| [`Svc::CmdDispatcher`][sdd-cmddisp] | Active | Routes ground commands to component handlers; tracks responses. |
| [`Svc::CmdSequencer`][sdd-cmdsequencer] | Active | Runs uploaded `.seq` command-sequence files. The deployment campaign should live here as data, not compiled logic, so the ground can reorder or abort it. |

**Telemetry and events**

| Component | Kind | Role |
|-----------|------|------|
| [`Svc::TlmChan`][sdd-tlmchan] or [`Svc::TlmPacketizer`][sdd-tlmpacketizer] | Active | Telemetry store and downlink. The packetizer is more bandwidth-efficient. |
| [`Svc::EventManager`][sdd-eventmanager] (+ [`ActiveTextLogger`][sdd-textlogger]) | Active | Event (EVR) logging and downlink. Instance is named `events`. |

**Time and parameters**

| Component | Kind | Role |
|-----------|------|------|
| [`Svc::PosixTime`][sdd-posixtime] / [`OsTime`][sdd-ostime] / `ChronoTime` | Passive | Timestamps for all telemetry and events. |
| [`Svc::PrmDb`][sdd-prmdb] | Active | Non-volatile parameter store. A place to latch one-time deployments. Persisting is a blocking flash write; keep it off the CmdDispatcher thread. |

**Rate groups (the tick chain)**

| Component | Kind | Role |
|-----------|------|------|
| Base tick source (platform timer / Drv) | — | Issues the base cycle. |
| [`Svc::RateGroupDriver`][sdd-rgdriver] | Passive | Divides the base tick into per-group cycles. |
| [`Svc::ActiveRateGroup`][sdd-activerategroup] (×N) | Active | One per rate. 10 Hz ADCS/deploy, 1 Hz managers, slow HK, whatever we need. Each owns a thread and respective queued and passive components hangs off these. |

**Health and fault**

| Component | Kind | Role |
|-----------|------|------|
| [`Svc::Health`][sdd-health] | Queued | Pings queued/active components and strokes the watchdog. Its `Run` port is sync off a rate group and drives `WdogStroke` on that thread, so a dead tick chain means the watchdog is not stroked, which means a reset. This is the fail-closed keystone. The queue exists for async `PingReturn` from many component threads. |
| [`Svc::FatalHandler`][sdd-fatalhandler] | Passive | Handles [`FW_ASSERT`][fp-assert] fatals. |

**Memory, comms, files, system**

| Component | Kind | Role |
|-----------|------|------|
| [`Svc::BufferManager`][sdd-buffermanager] | Passive | `Fw::Buffer` pools for bulk data. No dynamic allocation after init. |
| [`Svc::FprimeFramer`][sdd-framer] / [`FprimeDeframer`][sdd-deframer] | Passive | Frame telemetry and events out; deframe uplink into commands. |
| [`Svc::ComQueue`][sdd-comqueue] | Active | Queues outgoing comm data. |
| [`Svc::ComStub`][sdd-comstub] / link driver | Passive/Drv | The actual link. Maps to the radio component and the inter-board bus driver. |
| [`Svc::FileUplink`][sdd-fileuplink] / [`FileDownlink`][sdd-filedownlink] / [`FileManager`][sdd-filemanager] | Active | File transfer to and from ground; on-board file ops. |
| [`Svc::DpManager`][sdd-dpmanager] / [`DpWriter`][sdd-dpwriter] / [`DpCatalog`][sdd-dpcatalog] | Active | Produce → write with metadata → catalog → downlink on request. |
| [`Svc::SystemResources`][sdd-sysres] | Passive | CPU / memory / uptime telemetry. |
| [`Svc::Version`][sdd-version] | Passive | Build and version telemetry. |

---

<!-- F´ v4.2.2 docs. Guides: lib/fprime/docs/<path>.md  SDDs: lib/fprime/<Module>/<Comp>/docs/sdd.md -->

[fp-ports-comps]: https://fprime.jpl.nasa.gov/v4.2.2/docs/user-manual/overview/03-port-comp-top/
[fp-cmd-evt]: https://fprime.jpl.nasa.gov/v4.2.2/docs/user-manual/overview/04-cmd-evt-chn-prm/
[fp-sm]: https://fprime.jpl.nasa.gov/v4.2.2/docs/how-to/define-state-machines/
[fp-amd]: https://fprime.jpl.nasa.gov/v4.2.2/docs/user-manual/design-patterns/app-man-drv/
[fp-manager-worker]: https://fprime.jpl.nasa.gov/v4.2.2/docs/user-manual/design-patterns/manager-worker/
[fp-health-pattern]: https://fprime.jpl.nasa.gov/v4.2.2/docs/user-manual/design-patterns/health-checking/
[fp-rate-group-pattern]: https://fprime.jpl.nasa.gov/v4.2.2/docs/user-manual/design-patterns/rate-group/
[fp-subtopologies]: https://fprime.jpl.nasa.gov/v4.2.2/docs/user-manual/design-patterns/subtopologies/
[fp-buffer-pool]: https://fprime.jpl.nasa.gov/v4.2.2/docs/user-manual/framework/memory-management/buffer-pool/
[fp-mem-alloc]: https://fprime.jpl.nasa.gov/v4.2.2/docs/user-manual/framework/memory-management/memory-allocation/
[fp-dp]: https://fprime.jpl.nasa.gov/v4.2.2/docs/user-manual/framework/data-products/
[fp-dp-howto]: https://fprime.jpl.nasa.gov/v4.2.2/docs/how-to/data-products/
[fp-driver-howto]: https://fprime.jpl.nasa.gov/v4.2.2/docs/how-to/develop-device-driver/
[fp-radio-howto]: https://fprime.jpl.nasa.gov/v4.2.2/docs/how-to/implement-radio-manager/
[fp-framing]: https://fprime.jpl.nasa.gov/v4.2.2/docs/how-to/custom-framing/
[fp-cai]: https://fprime.jpl.nasa.gov/v4.2.2/docs/reference/communication-adapter-interface/
[fp-ground-if]: https://fprime.jpl.nasa.gov/v4.2.2/docs/user-manual/framework/ground-interface/
[fp-porting]: https://fprime.jpl.nasa.gov/v4.2.2/docs/how-to/porting-guide/
[fp-platforms]: https://fprime.jpl.nasa.gov/v4.2.2/docs/user-manual/framework/supported-platforms/
[fp-baremetal]: https://fprime.jpl.nasa.gov/v4.2.2/docs/user-manual/framework/run-baremetal/
[fp-assert]: https://fprime.jpl.nasa.gov/v4.2.2/docs/user-manual/framework/assert/

[sdd-health]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/Health/docs/sdd/
[sdd-ping]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/Ping/docs/sdd/
[sdd-sched]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/Sched/docs/sdd/
[sdd-watchdog]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/WatchDog/docs/sdd/
[sdd-rgdriver]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/RateGroupDriver/docs/sdd/
[sdd-activerategroup]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/ActiveRateGroup/docs/sdd/
[sdd-cmddisp]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/CmdDispatcher/docs/sdd/
[sdd-cmdsequencer]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/CmdSequencer/docs/sdd/
[sdd-tlmchan]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/TlmChan/docs/sdd/
[sdd-tlmpacketizer]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/TlmPacketizer/docs/sdd/
[sdd-eventmanager]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/EventManager/docs/sdd/
[sdd-textlogger]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/ActiveTextLogger/docs/sdd/
[sdd-posixtime]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/PosixTime/docs/sdd/
[sdd-ostime]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/OsTime/docs/sdd/
[sdd-prmdb]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/PrmDb/docs/sdd/
[sdd-fatalhandler]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/FatalHandler/docs/sdd/
[sdd-buffermanager]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/BufferManager/docs/sdd/
[sdd-framer]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/FprimeFramer/docs/sdd/
[sdd-deframer]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/FprimeDeframer/docs/sdd/
[sdd-comqueue]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/ComQueue/docs/sdd/
[sdd-comstub]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/ComStub/docs/sdd/
[sdd-fileuplink]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/FileUplink/docs/sdd/
[sdd-filedownlink]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/FileDownlink/docs/sdd/
[sdd-filemanager]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/FileManager/docs/sdd/
[sdd-dpmanager]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/DpManager/docs/sdd/
[sdd-dpwriter]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/DpWriter/docs/sdd/
[sdd-dpcatalog]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/DpCatalog/docs/sdd/
[sdd-sysres]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/SystemResources/docs/sdd/
[sdd-version]: https://fprime.jpl.nasa.gov/v4.2.2/Svc/Version/docs/sdd/
[sdd-linuxuart]: https://fprime.jpl.nasa.gov/v4.2.2/Drv/LinuxUartDriver/docs/sdd/

[drv-gpio]: https://github.com/nasa/fprime/tree/v4.2.2/Drv/LinuxGpioDriver
[drv-i2c]: https://github.com/nasa/fprime/tree/v4.2.2/Drv/LinuxI2cDriver
[drv-spi]: https://github.com/nasa/fprime/tree/v4.2.2/Drv/LinuxSpiDriver