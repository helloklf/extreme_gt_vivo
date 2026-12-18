#!/system/bin/sh
# iQOO Neo9 adaptation probe.
# Run as root on the device, then pull /sdcard/vivo_cms to the PC.

OUT=${1:-/sdcard/vivo_cms}
mkdir -p "$OUT"

{
  echo "=== TIME ==="
  date

  echo "=== KERNEL ==="
  uname -a
  cat /proc/version 2>/dev/null
  echo

  echo "=== PROPS ==="
  getprop | grep -Ei 'ro\.product\.model|ro\.product\.device|ro\.product\.vendor\.device|ro\.vivo|ro\.boot\.hardware|ro\.build\.version|ro\.build\.fingerprint|ro\.bootloader' 2>/dev/null
  echo

  echo "=== LOADED MODULES ==="
  lsmod 2>/dev/null | grep -Ei 'vfcs|cms|qti_battery|thermal'
  echo

  echo "=== VENDOR MODULE FILES ==="
  for d in /vendor_dlkm/lib/modules /vendor/lib/modules /vendor_dlkm/lib/modules/1 /vendor/lib/modules/1; do
    [ -d "$d" ] || continue
    ls -la "$d" 2>/dev/null | grep -Ei 'vfcs|cms|qti_battery' || true
  done
  echo

  echo "=== CMS CLASS ==="
  CMS=/sys/class/cms_class
  if [ -d "$CMS" ]; then
    ls -la "$CMS" 2>/dev/null
    for n in cms_enable fixed_temp primary_board_temp main_batt_temp bat_btb_temp \
             game_bypass_charge_flag htccc_enable switch_state intell_param_type \
             vchg_state debug_chg_cur charging_technology charging_speed \
             adapter_power battery_heating_tboard_thermal_limit \
             battery_heating_tz_shell_thermal_limit \
             cell1_voltage cell2_voltage freq_test; do
      p="$CMS/$n"
      if [ -e "$p" ]; then
        echo "--- $n ---"
        cat "$p" 2>/dev/null
        echo
      fi
    done
  else
    echo "cms_class missing"
  fi
  echo

  echo "=== VFCS CLASS ==="
  VF=/sys/class/vfcs_class
  if [ -d "$VF" ]; then
    ls -la "$VF" 2>/dev/null
    for p in "$VF"/*; do
      [ -f "$p" ] || continue
      echo "--- $p ---"
      cat "$p" 2>/dev/null
      echo
    done
  else
    echo "vfcs_class missing"
  fi
  echo

  echo "=== POWER SUPPLY ==="
  for n in battery usb mcu vfcs-fchg; do
    p="/sys/class/power_supply/$n"
    [ -d "$p" ] || continue
    echo "--- $n uevent ---"
    cat "$p/uevent" 2>/dev/null
    for k in status capacity voltage_now current_now temp charge_type; do
      if [ -r "$p/$k" ]; then
        printf '%s=' "$k"
        cat "$p/$k" 2>/dev/null
      fi
    done
    echo
  done
  echo

  echo "=== THERMAL ZONES ==="
  for z in /sys/class/thermal/thermal_zone*; do
    [ -r "$z/type" ] || continue
    printf '%s type=%s temp=%s emul=%s\n' "$z" \
      "$(cat "$z/type" 2>/dev/null)" \
      "$(cat "$z/temp" 2>/dev/null)" \
      "$(cat "$z/emul_temp" 2>/dev/null)"
  done
  echo

  echo "=== COOLING DEVICES ==="
  for c in /sys/class/thermal/cooling_device*; do
    [ -r "$c/type" ] || continue
    printf '%s type=%s cur=%s max=%s\n' "$c" \
      "$(cat "$c/type" 2>/dev/null)" \
      "$(cat "$c/cur_state" 2>/dev/null)" \
      "$(cat "$c/max_state" 2>/dev/null)"
  done
  echo

  echo "=== VOTABLE ==="
  mountpoint -q /sys/kernel/debug 2>/dev/null || mount -t debugfs none /sys/kernel/debug 2>/dev/null
  for v in /sys/kernel/debug/pmic-votable/USER_IBAT/status \
           /sys/kernel/debug/pmic-votable/DCHG_FCC/status \
           /sys/kernel/debug/pmic-votable/USER_IBUS/status; do
    if [ -r "$v" ]; then
      echo "--- $v ---"
      cat "$v" 2>/dev/null
      echo
    fi
  done
  echo

  echo "=== DT CHARGE PROPS ==="
  for base in /sys/firmware/devicetree/base/soc/vfcs \
              /sys/firmware/devicetree/base/soc/vfcs_cms \
              /sys/firmware/devicetree/base/soc/pmic-glink/cms_v5; do
    [ -d "$base" ] || continue
    echo "--- $base ---"
    for p in "$base"/vivo,*; do
      [ -f "$p" ] || continue
      printf '%s ' "$(basename "$p")"
      od -An -tx1 "$p" 2>/dev/null | tr -d ' \n'
      echo
    done
  done
  echo

  echo "=== DT FB TABLES ==="
  find /sys/firmware/devicetree/base -type f \
    \( -name 'vivo,*fbon-tc-data' -o -name 'vivo,*fboff-tc-data' \) 2>/dev/null | \
  while read -r f; do
    echo "--- $f ---"
    od -An -tx1 "$f" 2>/dev/null | tr -d ' \n'
    echo
  done
  echo
} > "$OUT/neo9_probe.txt"

for m in vfcs-cms-core vfcs-core vfcs-fchg-core vfcs-misc-core qti_battery_charger; do
  for d in /vendor_dlkm/lib/modules /vendor/lib/modules; do
    if [ -f "$d/$m.ko" ]; then
      cp "$d/$m.ko" "$OUT/$m.ko" 2>/dev/null
      break
    fi
  done
done

if [ -f /proc/config.gz ]; then
  cp /proc/config.gz "$OUT/config.gz" 2>/dev/null
fi

if [ -d /sys/firmware/devicetree/base ]; then
  cd /sys/firmware/devicetree/base || exit 0
  files=$(find . -name 'cms_v*' 2>/dev/null)
  if [ -n "$files" ]; then
    tar cf "$OUT/cmsdt.tar" $files 2>/dev/null
  fi
fi

echo "DONE: $OUT"
echo "Pull with: adb pull $OUT"
