// SPDX-License-Identifier: GPL-3.0-or-later
package platform.handheld

import chisel3._
import chisel3.util._

// One nearest-neighbour request per output pixel. The memory controller
// handles repeated addresses/rows. Scaling never changes the source raster.
class GameBubScaler(
  width: Int, height: Int, aspectX: Int, aspectY: Int,
  lcdWidth: Int, lcdHeight: Int, lcdLeft: Int, lcdRotated: Boolean,
  latency: Int
) extends Module {
  require(width > 0 && height > 0 && aspectX > 0 && aspectY > 0)
  val io = IO(new Bundle {
    val x = Input(UInt(10.W))
    val y = Input(UInt(10.W))
    val hdmi = Input(Bool())
    val integer = Input(Bool())
    val vblank = Input(Bool())
    val visible = Output(Bool())
    val read = Output(Bool())
    val address = Output(UInt(log2Ceil(width * height).W))
    val sourceX = Output(UInt(log2Ceil(width).W))
    val sourceY = Output(UInt(log2Ceil(height).W))
    val lineBufferCompatible = Output(Bool())
  })

  val integer = RegInit(false.B)
  when (io.vblank) { integer := io.integer }

  // Prefetch along the physical scan direction. During the back porch
  // the framework supplies negative positions modulo 1024.
  val rotated = lcdRotated.B && !io.hdmi
  val x = Mux(rotated, io.x, io.x + latency.U)
  val y = Mux(rotated, io.y + latency.U, io.y)

  // Compute the ratio at elaboration. Round the step up so exact pixel
  // boundaries never round down. At most 720 steps, error < 1/720 pixel.
  def source(pos: UInt, src: Int, dst: Int): UInt = {
    val bits = 20
    val step = ((src.toLong << bits) + dst - 1) / dst
    (pos * step.U) >> bits
  }

  def scan(w: Int, h: Int, left: UInt): (Bool, Bool, UInt, UInt, UInt, Bool) = {
    require(w <= 720 && h <= 480)
    val scale = (w / width).min(h / height).min(2)
    require(scale >= 1, s"Integer mode cannot fit ${width}x$height in ${w}x$h")
    val arW = math.min(w.toLong, h.toLong * aspectX / aspectY).toInt
    val arH = math.min(h.toLong, w.toLong * aspectY / aspectX).toInt
    require(arW > 0 && arH > 0)
    val intW = width * scale
    val intH = height * scale
    val x0 = left + Mux(integer, ((w - intW) / 2).U(10.W), ((w - arW) / 2).U(10.W))
    val y0 = Mux(integer, ((h - intH) / 2).U(10.W), ((h - arH) / 2).U(10.W))
    val winW = Mux(integer, intW.U, arW.U)
    val winH = Mux(integer, intH.U, arH.U)
    def inside(px: UInt, py: UInt): Bool =
      px >= x0 && px < x0 + winW && py >= y0 && py < y0 + winH

    val dx = x - x0
    val dy = y - y0
    val sx = Mux(integer, dx >> log2Ceil(scale), source(dx, width, arW))
    val sy = Mux(integer, dy >> log2Ceil(scale), source(dy, height, arH))
    val read = inside(x, y)
    (inside(io.x, io.y), read, Mux(read, sy * width.U + sx, 0.U), sx, sy, winH >= (2 * height).U)
  }

  // Rev 4 and HDMI use the same visible area, so share the arithmetic.
  val (visible, read, address, sourceX, sourceY, lineBufferCompatible) = if (lcdWidth == 720 && lcdHeight == 480) {
    scan(720, 480, Mux(io.hdmi, 0.U, lcdLeft.U))
  } else {
    val lcd = scan(lcdWidth, lcdHeight, lcdLeft.U)
    val hdmi = scan(720, 480, 0.U)
    (Mux(io.hdmi, hdmi._1, lcd._1), Mux(io.hdmi, hdmi._2, lcd._2),
      Mux(io.hdmi, hdmi._3, lcd._3),
      Mux(io.hdmi, hdmi._4, lcd._4),
      Mux(io.hdmi, hdmi._5, lcd._5),
      Mux(io.hdmi, hdmi._6, lcd._6))
  }
  io.visible := visible
  io.read := read
  io.address := address
  io.sourceX := sourceX
  io.sourceY := sourceY
  io.lineBufferCompatible := lineBufferCompatible
}
