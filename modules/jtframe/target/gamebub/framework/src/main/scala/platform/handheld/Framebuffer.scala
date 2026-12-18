// SPDX-License-Identifier: GPL-3.0-or-later
package platform.handheld

import chisel3._
import chisel3.util._
import lib.mem.MemoryInterface
import net.gamebub.framework.interface.SramV0
import xilinx.{XpmCdcHandshake, XpmCdcSingle, XpmCdcSyncRst, XpmFifoAsync}

// The framework still owns frame presentation, scaling, filtering and the OSD.
// Logical page numbers toggle even in single-buffer mode for LCD synchronization.
class Framebuffer(width: Int, height: Int, bits: Int, single: Boolean, external: Boolean) extends Module {
  val latency = if (external) 4 else 3
  val aw = log2Ceil(width * height)
  val spiBits = if (bits > 16) 32 else 16
  val io = IO(new Bundle {
    val av = Input(Clock())
    val write = Input(Bool())
    val writePage = Input(UInt(1.W))
    val writeAddress = Input(UInt(aw.W))
    val writePixel = Input(UInt(bits.W))
    val completed = Input(UInt(1.W))
    val readyFrame = Output(UInt(1.W))
    val displayRead = Input(Bool())
    val displayPage = Input(UInt(1.W))
    val displayAddress = Input(UInt(aw.W))
    val pixel = Output(UInt(bits.W))
    val host = new MemoryInterface(24, spiBits)
    val sram = if (external) Some(new SramV0()) else None
  })

  val hostRead = io.host.enable && !io.host.write
  val hostAddress = (io.host.address >> log2Ceil(spiBits / 8))(aw - 1, 0)

  if (!external) {
    val ram = Seq.fill(if (single) 1 else 2) {
      SRAM(width * height, UInt(bits.W), readPortClocks = Seq(io.av),
        writePortClocks = Seq(), readwritePortClocks = Seq(clock))
    }
    for ((page, i) <- ram.zipWithIndex) {
      val display = page.readPorts(0)
      display.enable := single.B || io.displayPage === i.U
      display.address := io.displayAddress

      val port = page.readwritePorts(0)
      val write = io.write && (single.B || io.writePage === i.U)
      port.enable := write || (hostRead && (single.B || io.completed === i.U))
      port.isWrite := write
      port.address := Mux(write, io.writeAddress, hostAddress)
      port.writeData := io.writePixel
    }
    withClock(io.av) {
      val pixels = ram.map(page => RegNext(RegNext(page.readPorts(0).data)))
      io.pixel := (if (single) pixels.head else Mux(io.displayPage.asBool, pixels(1), pixels(0)))
      io.readyFrame := XpmCdcSingle(clock, io.completed.asBool).asUInt
    }

    if (single) {
      // The writer and SPI share the second port. A write takes priority.
      io.host.done := RegNext(io.host.enable && !io.write && !io.host.done, false.B)
      io.host.dataRead := ram.head.readwritePorts(0).readData
    } else {
      // Keep the framework's two-cycle SPI read from the completed page.
      val data = ram.map(page => RegNext(page.readwritePorts(0).readData))
      io.host.dataRead := Mux(io.completed.asBool, data(1), data(0))
      val stage = RegInit(0.U(2.W))
      stage := Mux(io.host.enable && stage =/= 2.U, stage + 1.U, 0.U)
      io.host.done := stage === 2.U
    }
  } else {
    // One 16-bit SRAM word per pixel. The high address bit selects a page
    // in double-buffer mode. Keep frame markers ordered behind pixel writes.
    def address(page: UInt, offset: UInt): UInt =
      if (single) offset.pad(18) else Cat(page, offset.pad(17))

    val avReset = withClock(io.av) { XpmCdcSyncRst(reset) }
    val bus = Module(new ExtModule(Map("BITS" -> bits)) {
      override val desiredName = "jtframe_gamebub_fb"
      val port = FlatIO(new Bundle {
        val clk = Input(Clock())
        val rst = Input(Bool())
        val display = Input(Bool())
        val address = Input(UInt(18.W))
        val pixel = Output(UInt(bits.W))
        val valid = Input(Bool())
        val pop = Output(Bool())
        val waddr = Input(UInt(18.W))
        val wdata = Input(UInt(bits.W))
        val host = Input(Bool())
        val haddr = Input(UInt(18.W))
        val hdata = Output(UInt(bits.W))
        val hdone = Output(Bool())
        val sram = new SramV0()
      })
    }).port
    bus.clk := io.av
    bus.rst := avReset.asBool
    bus.display := io.displayRead
    bus.address := address(io.displayPage, io.displayAddress)
    io.pixel := bus.pixel
    io.sram.get <> bus.sram

    val fifo = Module(new XpmFifoAsync(new Bundle {
      val marker = Bool()
      val address = UInt(18.W)
      val pixel = UInt(bits.W)
    }, 1024)).io
    val marker = io.completed =/= RegNext(io.completed, 0.U)
    fifo.writeClock := clock
    fifo.readClock := io.av
    fifo.reset := reset.asBool
    fifo.writeEnable := (io.write || marker) && !fifo.writeResetBusy && !fifo.full
    fifo.dataIn.marker := marker
    fifo.dataIn.address := Mux(marker, io.completed, address(io.writePage, io.writeAddress))
    fifo.dataIn.pixel := io.writePixel
    val valid = !fifo.empty && !fifo.readResetBusy
    bus.valid := valid && !fifo.dataOut.marker
    bus.waddr := fifo.dataOut.address
    bus.wdata := fifo.dataOut.pixel
    fifo.readEnable := valid && (fifo.dataOut.marker || bus.pop)
    io.readyFrame := withClockAndReset(io.av, avReset) {
      RegEnable(fifo.dataOut.address(0), false.B, valid && fifo.dataOut.marker)
    }

    // One SPI read can be in flight. Hold each payload until the receiving
    // domain has acknowledged it and the handshake is ready to rearm.
    val request = withClock(io.av) { Module(new XpmCdcHandshake(UInt(18.W))) }.io
    val response = Module(new XpmCdcHandshake(UInt(bits.W))).io
    val sent = RegInit(false.B)
    val send = RegInit(false.B)
    val launch = hostRead && !sent && !send && !request.sourceReceived
    when (launch) { sent := true.B; send := true.B }
    when (request.sourceReceived) { send := false.B }
    when (io.host.done) { sent := false.B }
    request.sourceClock := clock
    request.sourceInput := RegEnable(address(io.completed, hostAddress), launch)
    request.sourceSend := send
    request.destAck := DontCare
    io.host.done := response.destRequest || (io.host.enable && io.host.write)
    io.host.dataRead := response.destOutput
    response.sourceClock := io.av
    response.destAck := DontCare
    withClockAndReset(io.av, avReset) {
      val pending = RegInit(false.B)
      val returning = RegInit(false.B)
      when (request.destRequest) { pending := true.B }
      when (bus.hdone) { pending := false.B; returning := true.B }
      when (response.sourceReceived) { returning := false.B }
      bus.host := pending && !returning && !response.sourceReceived
      bus.haddr := request.destOutput
      response.sourceInput := RegEnable(bus.hdata, bus.hdone)
      response.sourceSend := returning
    }
  }
}
