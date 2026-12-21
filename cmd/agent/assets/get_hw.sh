#!/bin/bash
case "$1" in
  temp)
    if command -v sensors >/dev/null 2>&1; then
      sensors 2>/dev/null | grep -Eo '\+[0-9]+\.[0-9]+C' | head -1 | tr -d '+C'
    else
      t=$(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | head -1)
      if [ -n "$t" ]; then awk "BEGIN{printf \"%.1f\", $t/1000}"; else echo -1; fi
    fi
    ;;
  disk)
    if command -v smartctl >/dev/null 2>&1; then
      smartctl -A /dev/sda 2>/dev/null | grep -Eo '99 [A-Za-z ]+0x[0-9a-fA-F]+ [0-9]+' | awk '{print $NF}'
    elif command -v nvme >/dev/null 2>&1; then
      nvme smart-log /dev/nvme0 2>/dev/null | grep -Eo 'percentage_used[ ]*:[ ]*[0-9]+' | awk '{print 100-$3}'
    else
      echo -1
    fi
    ;;
  *) echo -1 ;;
esac
