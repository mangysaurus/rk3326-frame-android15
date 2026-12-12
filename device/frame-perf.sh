#!/system/bin/sh
# Frame kiosk GPU watchdog: pin the Mali GPU's minimum clock to its maximum.
# Runs as root from init (see frame-perf.rc); only touches the GPU devfreq min_freq node.
# The Rockchip power HAL's "fixed performance mode" stops being honoured after a while,
# so this writes the floor directly and re-applies it every 30 s if something lowers it.
G=/sys/class/devfreq/ff400000.gpu
while true; do
  MAX=$(cat $G/max_freq)
  if [ "$(cat $G/min_freq)" != "$MAX" ]; then
    echo "$MAX" > $G/min_freq && log -t frame-perf "gpu min_freq set to $MAX"
  fi
  sleep 30
done
