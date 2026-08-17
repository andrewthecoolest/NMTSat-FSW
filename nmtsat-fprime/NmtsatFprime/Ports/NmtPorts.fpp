module Nmt {

  enum Discrete: U8 {
    LOW = 0
    HIGH = 1
  }

  enum HwStatus: U8 {
    OK = 0
    ERR_TIMEOUT = 1
    ERR_BUS = 2
    ERR_RANGE = 3
    ERR_NOT_READY = 4
    ERR_INHIBITED = 5
  }

  port DiscreteWrite(
                      level: Nmt.Discrete
                    ) -> Nmt.HwStatus

  port DiscreteRead(
                     ref level: Nmt.Discrete
                   ) -> Nmt.HwStatus

  port AnalogRead(
                   ref value: F32
                 ) -> Nmt.HwStatus

  port BusXfer(
                ref writeData: Fw.Buffer
                ref readData: Fw.Buffer
                timeoutUs: U32
              ) -> Nmt.HwStatus

}
