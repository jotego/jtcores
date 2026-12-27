# jtframe_lever

Checks the JTFRAME_LEVER button-to-lever conversion for four players:

- reset: the lever is at rest (high) and a button held through reset does not
  flip it,
- Toggle: a press flips the lever at the next frame sample (rising edge of
  `vs`), holding does not flip again, and bounces between two samples count
  as a single press,
- Hold: the lever follows the button without delay,
- switching from Hold to Toggle with a button held leaves the lever at rest.
