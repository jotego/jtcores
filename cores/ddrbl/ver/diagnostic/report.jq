def marker_name:
    { "1":"start", "2":"busy", "3":"end", "4":"pause",
      "5":"no BSY", "6":"BSY timeout", "7":"playing", "8":"tone" }[tostring];

[.events[] | select(.address >= 256 and .address < 512)
 | .code = (.address - 256)
 | .state = ((.code / 16 | floor) | marker_name)
 | .slot = (.code % 16)
 | select(.state != null)] as $events
| if ($events|length) == 0 then error("No A6 markers") else
    foreach $events[] as $e (
        {};
        .duration = null
        | if $e.state == "busy" then .begin = $e
          elif $e.state == "end" and .begin.slot == $e.slot then
            .duration = ((($e.time_us - .begin.time_us + 4294967296) % 4294967296) / 1000)
            | .begin = null
          elif $e.state != "playing" then .begin = null
          else . end;
        [$e.time_us, (if $e.state == "tone" then "ABCFG"[($e.slot-11):($e.slot-10)] elif $e.state == "pause" then "S" else $e.slot end), $e.state,
         (if .duration then "\(.duration) ms" else "" end)] | @tsv
    )
  end
