


# NMTSat F´ Component Types

Prospective F´ component kinds for each current instrument, to seed a draft topology.

**Type** = F´ component kind:
- **Active** — owns thread + queue.
- **Passive** — no thread, no queue, runs on the caller's thread.
- **Queued** — has a queue but no thread.


## Ports

Components never call each other directly. A component invokes an **output port** and the topology wires it to an **input port** of another component.

| Port kind | Handler runs on | Protection | Ladder rung |
|-----------|-----------------|------------|-------------|
| sync | caller's thread | none | passive + sync |
| guarded | caller's thread | component-wide mutex | passive + guarded |
| async | component's own thread (active) or a borrowed thread (queued) | queue serializes | queued / active |

**Special ports** every component gets (wired to the framework services below): `cmdIn`/`cmdResponseOut` (commands), `tlmOut` (telemetry → TlmChan), `logOut` (events → EventLogger), `timeGetPort` (timestamps → Time), `prmGet`/`prmSet` (params → PrmDb), `schedIn` (rate-group tick), `pingIn`/`pingOut` (Health).


## Subsystem managers

| Component | Type | Notes |
|-----------|------|-------|
| Payload manager | Active | One thread, one heartbeat for all payload instruments. Owns control + health + EPS-mediated recovery (fault detect → power-cycle load switch → re-init). Rolls instrument health into subsystem health. |
| ADCS manager | Active | Owns passive ADCS sensors/actuators, runs the control loop, and emits telemetry and health on its own tick. |
| Mode manager | Queued | Spacecraft mode: PRE-DEPLOY / SAFE / NOMINAL / SCIENCE / COMMS (~1 Hz). Requests arrive from several threads (ground cmd, EPS low-battery, radio LOS timeout, ADCS tumble, HK over-temp); decisions are periodic → queued. A flat **policy peer** that requests transitions, it does not own other managers. |

> **PRE-DEPLOY**: first-boot inhibit mode with payload off, TX and burnwires blocked, RX + housekeeping only until the launch-mandated hold-off passes and ground gives GO. Deploy inhibit must also be enforced in hardware, not software alone.

## Power

| Component | Type | Notes |
|-----------|------|-------|
| EPS | Passive | Low rate (~1KB/s). Rate-group driven for telemetry reads. Potentially used for manager-mediated instrument power-cycle recovery. |

## Payload

| Component | Type | Notes |
|-----------|------|-------|
| VLF receiver | Passive (control) + buffered data plane | Control/health interface owned by Payload manager (passive, low rate). Raw ~100KB/s stream rides a buffered data-plane path (`Svc::BufferManager` → framer → storage/downlink), not the manager thread. Mission-critical uptime via manager health loop. |
| Search coil magnetometer | Passive (control) + buffered data plane | Same split-plane pattern as VLF. Shares boom with VHF beacon antenna. |
| Beacon transmitter | Passive | Write, VERY LOW (<1KB/s). Command-driven (acts on event, not tick). No thread needed. 150/400/1067 MHz. |
| Optics (TBD) | TBD | Secondary, still being evaluated; no longer in systems diagrams. Deferred. |

## Radio

| Component | Type | Notes |
|-----------|------|-------|
| Link / X/UHF radio | Active | >10MB/s, blocking I/O + async/interrupt-driven RX → thread justified. Most sensitive trust boundary: uplink command path. Concentrate command validation / auth here. |

## ADCS

| Component | Type | Notes |
|-----------|------|-------|
| Navigation magnetometer | Passive | LOW (~1KB/s). Polled under ADCS manager. |
| Star tracker | Active | Heavy compute / star-pattern matching. Might be own computer, otherwise priority justified. |
| Sun sensor | Passive | LOW. Polled under ADCS manager. |
| Gyroscope | Passive | LOW. Polled under ADCS manager. |
| Magnetorquer | Passive | Write, LOW. Command/loop-driven actuator, no thread. |
| Reaction wheel | Passive | Read/Write, LOW. Command/loop-driven; telemetry polled under ADCS manager. |

## Navigation

| Component | Type | Notes |
|-----------|------|-------|
| GPS receiver | Passive | LOW (~1KB/s). Rate-group / manager polled. |

## General sensors

Passive sensors on a slow housekeeping (HK) rate group, with a thin HK monitor doing freshness + status rollup.

| Component | Type | Notes |
|-----------|------|-------|
| Thermal / various (TBD) | Passive | Distributed sensors, low rate. Polled on the slow HK rate group. No queue. |
| HK monitor | Passive | Ticked by the slow HK rate group. Reads all HK channels, stamps last-good time per channel, emits per-channel status (OK/STALE/FAIL) + one aggregate `HK_HEALTH`. Passive because it's pure poll-and-report. |

## Deployables

The four burnwire deploys are one Queued deploy controller on a slow rate group, not four passive components.  

| Component | Type | Notes |
|-----------|------|-------|
| Deploy controller | Queued | Single controller for all burnwire channels (VLF antenna, VHF beacon antenna / search coil boom, UHF antenna, solar panel). |

**Channels driven by the controller** (each an arm/fire two-step, guarded):

| Channel | Notes |
|---------|-------|
| VLF antenna deploy | Burnwire. Irreversible. |
| VHF beacon antenna / search coil boom deploy (TBD) | Burnwire. Shared boom (beacon antenna + search coil). Irreversible. |
| UHF antenna deploy (TBD) | Burnwire. Irreversible. |
| Solar panel deploy | Burnwire. Irreversible. |

**Why Queued, not Passive:**
- **CPU-cheap timing.** The burn is a state machine on a slow rate group: each tick reads the clock, checks the deadline, advances state; most ticks are `IDLE → return`. 
- **Fails closed.** Arm/fire arrive on the CmdDispatcher thread; the burn timer advances on the rate-group thread. Same state but two separate threads. Queued serializes both onto one borrowed (rate-group) thread → single-threaded state access, no mutex. And if the rate group dies, a FIRE only *enqueues*; it never dispatches → the GPIO never latches ON with no timer to turn it off. Passive would fail **open** (latch ON with nothing to clear it); queued fails **closed**. For ordnance, fail-closed.
- **Health-visible.** `Svc::Health` can only ping components that have a queue. A queued controller is a ping target and a passive one is invisible to Health.
- **Cross-deploy interlock.** One place to enforce "never fire two burnwires at once" (double current draw on a cold battery), because all channels share one thread and one state machine.


## F´ Defaults

> Kinds below verified against F´ `devel` (commit `8818e15`), *not* a tagged release. A pinned version may differ — re-check when the version is chosen (e.g. `ActiveLogger` was renamed `EventManager`).

**Command & sequencing**

| Component | Type | Role |
|-----------|------|------|
| Svc::CmdDispatcher (`CommandDispatcher`) | Active | Routes ground commands to component handlers; tracks responses. |
| Svc::CmdSequencer | Active | Runs uploaded command-sequence (`.seq`) files. The deployment campaign lives here as data, not compiled logic. Can reorder/abort from the ground. |

**Telemetry & events**

| Component | Type | Role |
|-----------|------|------|
| Svc::TlmChan *or* Svc::TlmPacketizer | Active | Telemetry store + downlink. Packetizer is more bandwidth-efficient. |
| Svc::EventManager (+ ActiveTextLogger) | Active | Event (EVR) logging + downlink. (Formerly `Svc::ActiveLogger`.) |

**Time & parameters**

| Component | Type | Role |
|-----------|------|------|
| Svc::Time (platform impl: PosixTime / ChronoTime / OsTime) | Passive | Timestamps for all telemetry/events. |
| Svc::PrmDb | Active | Non-volatile parameter store. Used to track one-time deployments. Persist = **blocking flash write**; keep off the CmdDispatcher thread. |

**Rate groups (the tick chain)**

| Component | Type | Role |
|-----------|------|------|
| base tick source (platform timer / Drv) | — | Issues the base cycle. |
| Svc::RateGroupDriver | Passive | Divides the base tick into per-group cycles. |
| Svc::ActiveRateGroup (×N) | Active | One per rate (e.g. fast ADCS control loop; slow HK/deploy). Each owns a thread. Everything passive hangs off these. |

**Health & fault**

| Component | Type | Role |
|-----------|------|------|
| Svc::Health | Queued | Pings queued/active components, strokes the watchdog. `Run` port is **sync** off a rate group and drives `WdogStroke` on that thread → dead tick chain = watchdog not stroked = reset (fail-closed keystone, confirmed from source). Queue exists for the async `PingReturn` from many component threads. |
| Svc::FatalHandler | Passive | Handles `FW_ASSERT` fatals. |
| Watchdog driver | Drv | What Health strokes. Backstops software with hardware. |

**Memory & buffers**

| Component | Type | Role |
|-----------|------|------|
| Svc::BufferManager | Passive | `Fw::Buffer` pools for bulk data (VLF/SCM data plane). No dynamic alloc after init. |

**Comms (uplink / downlink)**

| Component | Type | Role |
|-----------|------|------|
| Svc::FprimeFramer | Passive | Frames telemetry + events for downlink. |
| Svc::FprimeDeframer | Passive | Deframes uplink → commands. |
| Svc::ComQueue | Active | Queues outgoing comm data (newer F´). |
| Svc::ComStub / link driver | Passive/Drv | The actual link. Maps to the Link/X-UHF radio component + the inter-board bus driver (CSP/CAN, TBD). |

**Files & data products**

| Component | Type | Role |
|-----------|------|------|
| Svc::FileUplink / FileDownlink / FileManager | Active (all three) | File transfer to/from ground; on-board file ops. |
| Svc::DpManager / DpWriter / DpCatalog | Active (all three) | Produce → write with metadata → catalog → downlink on request. |

**System**

| Component | Type | Role |
|-----------|------|------|
| Svc::SystemResources | Passive | CPU / memory / uptime telemetry. |
| Svc::Version | Passive | Build / version telemetry. |




