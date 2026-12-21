cat << 'SCRIPT' | sudo tee /usr/local/bin/get_hw.sh > /dev/null
#!/bin/bash
export LC_NUMERIC=C
METRIC="$1"

if [ "$METRIC" = "temp" ]; then
    TEMP=$(sensors -j 2>/dev/null | python3 -c '
import sys, json, re
try:
    data = json.load(sys.stdin)
    vals = []
    def walk(obj):
        if isinstance(obj, dict):
            for k, v in obj.items():
                if re.match(r"temp[0-9]+_input", k) and isinstance(v, (int, float)) and 0 < v < 130:
                    vals.append(v)
                else:
                    walk(v)
        elif isinstance(obj, list):
            for i in obj:
                walk(i)
    walk(data)
    if vals:
        print(f"{max(vals):.1f}")
except Exception:
    pass
' 2>/dev/null)

    if [ -n "$TEMP" ]; then
        echo "$TEMP"
        exit 0
    fi

    for z in /sys/class/thermal/thermal_zone*/temp; do
        if [ -r "$z" ]; then
            VAL=$(cat "$z" 2>/dev/null)
            if [ -n "$VAL" ] && [ "$VAL" -gt 1000 ] && [ "$VAL" -lt 130000 ]; then
                awk "BEGIN {printf \"%.1f\n\", $VAL/1000}"
                exit 0
            fi
        fi
    done

    echo "-1"
    exit 0
fi

if [ "$METRIC" = "disk" ]; then
    ROOT_SRC=$(findmnt -n -o SOURCE / 2>/dev/null)
    BASE_DISK=$(lsblk -s -no NAME,TYPE "$ROOT_SRC" 2>/dev/null | awk '$2=="disk"{print $1; exit}')
    DEV="/dev/${BASE_DISK}"
    [[ "$DEV" == /dev/nvme* ]] && DEV=$(echo "$DEV" | sed -E 's/(nvme[0-9]+n[0-9]+).*/\1/')

    if [ -z "$BASE_DISK" ] || [ ! -b "$DEV" ]; then
        echo "-1"
        exit 0
    fi

    sudo -n /usr/sbin/smartctl -a -j "$DEV" 2>/dev/null | python3 -c '
import sys, json
try:
    data = json.load(sys.stdin)
    passed = data.get("smart_status", {}).get("passed")
    if passed is False:
        print("102")
        sys.exit(0)
    nvme_used = data.get("nvme_smart_health_information_log", {}).get("percentage_used")
    if nvme_used is not None:
        print(max(0, 100 - int(nvme_used)))
        sys.exit(0)
    for attr in data.get("ata_smart_attributes", {}).get("table", []):
        if attr.get("id") in (177, 202, 231, 232, 233):
            val = attr.get("value")
            if isinstance(val, int) and 0 <= val <= 100:
                print(val)
                sys.exit(0)
    print("101" if passed is True else "-1")
except Exception:
    print("-1")
'
    exit 0
fi
SCRIPT
sudo chmod +x /usr/local/bin/get_hw.sh

