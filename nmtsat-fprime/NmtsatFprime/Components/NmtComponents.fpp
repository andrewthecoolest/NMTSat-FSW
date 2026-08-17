module Nmt {

  queued component ModeManager {
    sync input port run: Svc.Sched
    async input port pingIn: Svc.Ping
    output port pingOut: Svc.Ping
  }

  queued component AdcsManager {
    sync input port run: Svc.Sched
    async input port pingIn: Svc.Ping
    output port pingOut: Svc.Ping
  }

  queued component SystemManager {
    sync input port run: Svc.Sched
    async input port pingIn: Svc.Ping
    output port pingOut: Svc.Ping
  }

  queued component DeployController {
    sync input port run: Svc.Sched
    output port burnwireSet: [4] Nmt.DiscreteWrite
    output port deploySwitchGet: [4] Nmt.DiscreteRead
    output port burnCurrentGet: [4] Nmt.AnalogRead
    async input port pingIn: Svc.Ping
    output port pingOut: Svc.Ping
  }

  passive component Eps {
    sync input port run: Svc.Sched
    output port busXfer: Nmt.BusXfer
  }

  passive component HkMonitor {
    sync input port run: Svc.Sched
    output port hkChannelGet: [16] Nmt.AnalogRead
  }

  passive component VlfReceiver {
    output port busXfer: Nmt.BusXfer
  }

  passive component SearchCoilMag {
    output port busXfer: Nmt.BusXfer
  }

  passive component BeaconTx {
    output port busXfer: Nmt.BusXfer
  }

  active component Radio {
    async input port run: Svc.Sched
    output port busXfer: Nmt.BusXfer
    async input port pingIn: Svc.Ping
    output port pingOut: Svc.Ping
  }

  passive component Magnetometer {
    output port busXfer: Nmt.BusXfer
  }

  passive component Gyroscope {
    output port busXfer: Nmt.BusXfer
  }

  passive component SunSensor {
    output port busXfer: Nmt.BusXfer
  }

  passive component Magnetorquer {
    output port busXfer: Nmt.BusXfer
  }

  passive component ReactionWheel {
    output port busXfer: Nmt.BusXfer
  }

  active component StarTracker {
    async input port run: Svc.Sched
    output port busXfer: Nmt.BusXfer
    async input port pingIn: Svc.Ping
    output port pingOut: Svc.Ping
  }

  passive component GpsReceiver {
    sync input port run: Svc.Sched
    output port busXfer: Nmt.BusXfer
  }

  passive component GpioDriver {
    guarded input port discreteWrite: [16] Nmt.DiscreteWrite
    guarded input port discreteRead: [16] Nmt.DiscreteRead
  }

  passive component AdcDriver {
    guarded input port analogRead: [16] Nmt.AnalogRead
  }

  passive component BusDriver {
    guarded input port busXfer: [16] Nmt.BusXfer
  }

  passive component WatchdogDriver {
    guarded input port stroke: Svc.WatchDog
  }

}
