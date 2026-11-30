#!/bin/sh
# ============================================================
# الملعب - تثبيت محرك AceStream على تلفزيون LG webOS مروّت
# مُعدّ خصيصًا لـ LM6370PVA (webOS 4) وأي webOS مروّت 32-bit ARM
# المحرك: sshmanko/acestream-armv7 v3.1.33 (محرك رسمي ARM جوّه chroot)
# شغّل السكربت ده كروت على التلفزيون:  sh install.sh
# ============================================================
set -e

DEST=/media/developer/acestream
INITD=/var/lib/webosbrew/init.d
PKG_URL=https://codeload.github.com/sshmanko/acestream-armv7/tar.gz/refs/tags/3.1.33
PKG_LOCAL="$(cd "$(dirname "$0")" && pwd)/acestream-3.1.33.tar.gz"

echo "== فحوصات أساسية =="
[ "$(id -u)" = "0" ] || { echo "لازم تكون root"; exit 1; }
command -v chroot >/dev/null 2>&1 || ls /usr/sbin/chroot >/dev/null 2>&1 || { echo "chroot مش موجود على النظام"; exit 1; }
[ -d /media/developer ] || { echo "/media/developer مش موجود - التلفزيون مش مروّت صح؟"; exit 1; }

# اختبار إن المكان بيقبل تنفيذ ملفات (مش noexec)
echo '#!/bin/sh' > /media/developer/.exec-test && echo 'exit 0' >> /media/developer/.exec-test
chmod +x /media/developer/.exec-test
if ! /media/developer/.exec-test 2>/dev/null; then
  echo "/media/developer مش بيسمح بالتنفيذ (noexec) - ابعت ناتج الفحص للباني"
  rm -f /media/developer/.exec-test
  exit 1
fi
rm -f /media/developer/.exec-test

FREE_KB=$(df -k /media/developer | tail -1 | awk '{print $4}')
[ "$FREE_KB" -gt 204800 ] || { echo "مساحة مش كفاية في /media/developer (محتاجين 200 ميجا)"; exit 1; }
echo "تمام: root + chroot + تنفيذ + مساحة"

echo "== تحميل المحرك =="
mkdir -p "$DEST"
cd "$DEST"
if [ ! -d androidfs ]; then
  if [ -f "$PKG_LOCAL" ]; then
    echo "هستخدم النسخة المحلية: $PKG_LOCAL"
    tar xzf "$PKG_LOCAL"
  else
    if command -v curl >/dev/null 2>&1; then
      curl -L -o /tmp/acestream.tar.gz "$PKG_URL"
    elif command -v wget >/dev/null 2>&1; then
      wget -O /tmp/acestream.tar.gz "$PKG_URL"
    else
      echo "مفيش curl ولا wget - نزّل $PKG_URL وحطه جنب السكربت باسم acestream-3.1.33.tar.gz"
      exit 1
    fi
    tar xzf /tmp/acestream.tar.gz -C "$DEST"
    rm -f /tmp/acestream.tar.gz
  fi
  mv acestream-armv7-3.1.33/* . 2>/dev/null || true
  rm -rf acestream-armv7-3.1.33
else
  echo "المحرك موجود already - هكمل على الإعدادات"
fi

echo "== كتابة الإعدادات =="
TOKEN=$(od -An -N16 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
[ -z "$TOKEN" ] && TOKEN="malaab$(date +%s)"

cat > "$DEST/androidfs/acestream.engine/acestream.conf" <<EOCONF
--client-console
--login
re.place@me
--password
ReplaceMe
--bind-all
--access-token
$TOKEN
--live-cache-type
memory
--live-cache-size
67108864
--vod-cache-type
memory
--vod-cache-size
67108864
--cache-dir
/storage/.ACEStream
--vod-drop-max-age
120
--max-file-size
2147483648
--live-buffer
25
--vod-buffer
10
--max-connections
200
--max-peers
40
--max-upload-slots
20
--download-limit
0
--upload-limit
500
--stats-report-interval
2
--slots-manager-use-cpu-limit
1
--core-dlr-periodic-check-interval
5
--check-live-pos-interval
5
--refill-buffer-interval
1
--core-skip-have-before-playback-pos
1
--webrtc-allow-outgoing-connections
1
--allow-user-config
--log-debug
0
--log-max-size
5000000
--log-backup-count
1
EOCONF

cat > "$DEST/start.sh" <<'EOSTART'
#!/bin/sh
ACEHOME="$(cd "$(dirname "$0")" && pwd)"
ROOTFS="$ACEHOME/androidfs"
LOG="$ACEHOME/acestream.log"
"$ACEHOME/stop.sh" >/dev/null 2>&1
mkdir -p "$ROOTFS/system" "$ROOTFS/storage" "$ROOTFS/dev" "$ROOTFS/proc" "$ROOTFS/sys" "$ROOTFS/system/etc"
[ -f "$ROOTFS/system/etc/resolv.conf" ] || cp -L /etc/resolv.conf "$ROOTFS/system/etc/resolv.conf"
if [ ! -f "$ROOTFS/system/etc/hosts" ]; then
  cp -L /etc/hosts "$ROOTFS/system/etc/hosts"
  echo '67.215.246.10 router.bittorrent.com' >> "$ROOTFS/system/etc/hosts"
  echo '212.129.33.59 dht.transmissionbt.com' >> "$ROOTFS/system/etc/hosts"
  echo '82.221.103.244 router.utorrent.com' >> "$ROOTFS/system/etc/hosts"
fi
mount -o bind /dev "$ROOTFS/dev" 2>/dev/null
mount -t proc proc "$ROOTFS/proc" 2>/dev/null
mount -t sysfs sysfs "$ROOTFS/sys" 2>/dev/null
chmod 755 "$ROOTFS/system/bin/"* "$ROOTFS/acestream.engine/python/bin/python" 2>/dev/null
nohup chroot "$ROOTFS" /system/bin/busybox sh -c "/system/bin/acestream.sh" >> "$LOG" 2>&1 &
i=0
while [ $i -lt 40 ]; do
  if command -v wget >/dev/null 2>&1; then
    wget -q -O - "http://127.0.0.1:6878/webui/api/service?method=get_version" 2>/dev/null | grep -q version && break
  elif command -v curl >/dev/null 2>&1; then
    curl -s "http://127.0.0.1:6878/webui/api/service?method=get_version" 2>/dev/null | grep -q version && break
  else
    sleep 5 && break
  fi
  sleep 1
  i=$((i+1))
done
IP=$(ifconfig 2>/dev/null | grep 'inet addr' | grep -v '127.0.0.1' | head -1 | cut -d: -f2 | awk '{print $1}')
[ -z "$IP" ] && IP=$(ip addr 2>/dev/null | grep 'inet ' | grep -v '127.0.0.1' | head -1 | awk '{print $2}' | cut -d/ -f1)
if [ $i -lt 40 ]; then
  echo "المحرك شغال: http://$IP:6878 (محليًا: http://127.0.0.1:6878)"
  exit 0
else
  echo "المحرك ماردش على 6878 - بص في اللوج: $LOG"
  exit 1
fi
EOSTART

cat > "$DEST/stop.sh" <<'EOSTOP'
#!/bin/sh
ACEHOME="$(cd "$(dirname "$0")" && pwd)"
ROOTFS="$ACEHOME/androidfs"
for pid in $(ps w 2>/dev/null | grep -E 'acestream\.engine/python/bin/python|/system/bin/acestream\.sh' | grep -v grep | awk '{print $1}'); do
  kill -9 "$pid" 2>/dev/null
done
sleep 1
umount "$ROOTFS/proc" 2>/dev/null
umount "$ROOTFS/sys" 2>/dev/null
umount "$ROOTFS/dev" 2>/dev/null
echo "المحرك اتوقف"
EOSTOP

cat > "$DEST/uninstall.sh" <<'EOUNIN'
#!/bin/sh
ACEHOME="$(cd "$(dirname "$0")" && pwd)"
"$ACEHOME/stop.sh" >/dev/null 2>&1
rm -f /var/lib/webosbrew/init.d/acestream
cd /
rm -rf "$ACEHOME"
echo "اتمسح كل حاجة: المحرك + اللوج + التشغيل التلقائي."
EOUNIN

chmod +x "$DEST/start.sh" "$DEST/stop.sh" "$DEST/uninstall.sh"

echo "== التشغيل التلقائي مع البوت =="
mkdir -p "$INITD"
cat > "$INITD/acestream" <<EOINIT
#!/bin/sh
$DEST/start.sh >/dev/null 2>&1 &
exit 0
EOINIT
chmod +x "$INITD/acestream"
echo "اتفعل (لإلغائه: rm $INITD/acestream)"

echo ""
echo "== خلص التثبيت =="
echo "دلوقتي شغّل:  sh $DEST/start.sh"
echo "المحرك هيسمع على المنفذ 6878 على كل أجهزة الشبكة (--bind-all)"
echo "اللوج: $DEST/acestream.log"
