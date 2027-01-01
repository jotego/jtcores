// SPDX-License-Identifier: GPL-3.0-or-later
package platform.handheld

import chisel3._
import chisel3.experimental.IntParam
import chisel3.util.log2Ceil

class GameBubHdmiLines(width: Int, height: Int, bits: Int) extends BlackBox(Map(
  "WIDTH" -> IntParam(width), "HEIGHT" -> IntParam(height), "BITS" -> IntParam(bits)
)) {
  override def desiredName = "gamebub_hdmi_lines"

  val io = IO(new Bundle {
    val src_clk = Input(Clock())
    val src_reset = Input(Bool())
    val src_vblank = Input(Bool())
    val src_write = Input(Bool())
    val src_x = Input(UInt(log2Ceil(width).W))
    val src_y = Input(UInt(log2Ceil(height).W))
    val src_pixel = Input(UInt(bits.W))
    val dst_clk = Input(Clock())
    val dst_reset = Input(Bool())
    val native_active = Input(Bool())
    val hdmi_x = Input(UInt(10.W))
    val hdmi_y = Input(UInt(10.W))
    val frame_height = Input(UInt(10.W))
    val read_enable = Input(Bool())
    val read_x = Input(UInt(log2Ceil(width).W))
    val read_y = Input(UInt(log2Ceil(height).W))
    val pixel = Output(UInt(bits.W))
    val v_adjust = Output(UInt(2.W))
    val frame_ready = Output(Bool())
  })
}
