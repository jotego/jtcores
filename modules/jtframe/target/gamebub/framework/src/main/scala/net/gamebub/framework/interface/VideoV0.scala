package net.gamebub.framework.interface

import chisel3._
import chisel3.util._
import lib.video.ColorRGB

class VideoV0(
  /// Width of the video output, in pixels
  val videoWidth: Int,
  /// Height of the video output, in pixels
  val videoHeight: Int,
  /// Bits per pixel for the R channel.
  val colorDepthR: Int,
  /// Bits per pixel for the G channel.
  val colorDepthG: Int,
  /// Bits per pixel for the B channel.
  val colorDepthB: Int,
  /// Target frame period, in seconds.
  val framePeriod: Double,
  /// Framebuffer configuration at elaboration time.
  val framebufferInSram: Boolean = false,
  val aspectX: Int = 4,
  val aspectY: Int = 3,
  val hdmiNativeHTotal: Int = 858,
  val hdmiNativeVTotal: Int = 525,
) extends Bundle {
  val integerScale = Output(Bool())
  val hdmiNative = Output(Bool())
  val data = Output(ColorRGB.apply(colorDepthR, colorDepthG, colorDepthB))
  val dataEnable = Output(Bool())
  val vblank = Output(Bool())
  val hblank = Output(Bool())
}
