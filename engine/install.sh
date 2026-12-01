#!/bin/sh
# ============================================================
# الملعب - تثبيت محرك AceStream على تلفزيون LG webOS مروّت
# مُعدّ لـ LM6370PVA (webOS 4) وأي webOS مروّت 32-bit ARM
# المحرك: sshmanko/acestream-armv7 v3.1.33 (الأصلي ARM جوّه chroot)
#
# الاستخدام (من SSH كـ root على التلفزيون):
#   sh install.sh                تثبيت / تحديث (من غير تشغيل تلقائي)
#   sh install.sh --autostart    + تشغيل تلقائي مع البوت
#   sh install.sh --no-autostart يقفل التشغيل التلقائي
#   sh install.sh --fresh        يمسح المحرك وينزّل نسخة متحققة من جديد
#
# الأمان: الملف اللي بيتنزّل بيتأكد من بصمة sha256 قبل أي فك ضغط،
# والتحكم (بورت 6878) بيسمع على 127.0.0.1 بس (من غير --bind-all).
# ============================================================
set -e

DEST=/media/developer/acestream
INITD=/var/lib/webosbrew/init.d
PKG_URL=https://codeload.github.com/sshmanko/acestream-armv7/tar.gz/refs/tags/3.1.33
PKG_SHA256=68814edd41be9ecb07d18cfce769b5475c9a67128aa73212da28c94a06e70529
PKG_LOCAL="$(cd "$(dirname "$0")" && pwd)/acestream-3.1.33.tar.gz"

AUTOSTART=auto
FRESH=0
for a in "$@"; do
  case "$a" in
    --autostart)    AUTOSTART=on ;;
    --no-autostart) AUTOSTART=off ;;
    --fresh)        FRESH=1 ;;
    -h|--help)      sed -n '3,16p' "$0"; exit 0 ;;
    *) echo "خيار مش معروف: $a (الخيارات: --autostart --no-autostart --fresh)"; exit 1 ;;
  esac
done

echo "== فحوصات أساسية =="
[ "$(id -u)" = "0" ] || { echo "لازم تكون root"; exit 1; }
command -v chroot >/dev/null 2>&1 || ls /usr/sbin/chroot >/dev/null 2>&1 || { echo "chroot مش موجود على النظام"; exit 1; }
[ -d /media/developer ] || { echo "/media/developer مش موجود - التلفزيون مش مروّت صح؟"; exit 1; }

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

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  elif busybox sha256sum "$1" >/dev/null 2>&1; then busybox sha256sum "$1" | awk '{print $1}'
  elif command -v openssl >/dev/null 2>&1; then openssl dgst -sha256 "$1" | awk '{print $NF}'
  else return 1
  fi
}

verify_pkg() {
  GOT=$(sha256_of "$1") || {
    echo "مفيش أداة لحساب sha256 على التلفزيون (sha256sum / openssl) - مش هثبّت ملف مش متحقق منه."
    return 1
  }
  if [ "$GOT" != "$PKG_SHA256" ]; then
    echo "بصمة الملف مش مطابقة - وقفت."
    echo "المتوقع: $PKG_SHA256"
    echo "اللي جه: $GOT"
    echo "الملف اتغيّر أو التحميل ناقص. امسحه وجرّب تاني."
    return 1
  fi
  echo "البصمة مطابقة: $GOT"
}

echo "== المحرك =="
mkdir -p "$DEST"
if [ "$FRESH" = "1" ] && [ -d "$DEST/androidfs" ]; then
  echo "--fresh: هوقف المحرك وأمسح النسخة القديمة"
  [ -f "$DEST/stop.sh" ] && sh "$DEST/stop.sh" >/dev/null 2>&1 || true
  rm -rf "$DEST/androidfs"
fi

if [ ! -d "$DEST/androidfs" ]; then
  TMP=/tmp/ace-install-$$
  rm -rf "$TMP"; mkdir -p "$TMP"
  if [ -f "$PKG_LOCAL" ]; then
    SRC="$PKG_LOCAL"
    echo "هستخدم النسخة المحلية: $SRC"
  else
    SRC="$TMP/acestream-3.1.33.tar.gz"
    echo "بينزّل المحرك (31 ميجا)..."
    if command -v wget >/dev/null 2>&1; then
      wget -O "$SRC" "$PKG_URL" || { echo "التحميل فشل (wget) - اتأكد من النت وجرّب تاني"; rm -rf "$TMP"; exit 1; }
    elif command -v curl >/dev/null 2>&1; then
      curl -fL -o "$SRC" "$PKG_URL" || { echo "التحميل فشل (curl) - اتأكد من النت وجرّب تاني"; rm -rf "$TMP"; exit 1; }
    else
      echo "مفيش wget ولا curl. نزّل الملف من اللينك ده وحطه جنب السكربت باسم acestream-3.1.33.tar.gz:"
      echo "$PKG_URL"
      rm -rf "$TMP"; exit 1
    fi
  fi
  verify_pkg "$SRC" || { rm -rf "$TMP"; exit 1; }
  tar xzf "$SRC" -C "$TMP" || { echo "فك الضغط فشل - الملف بايظ"; rm -rf "$TMP"; exit 1; }
  [ -d "$TMP/acestream-armv7-3.1.33/androidfs" ] || { echo "الملف مش جوّاه الشكل المتوقع - وقفت"; rm -rf "$TMP"; exit 1; }
  mv "$TMP/acestream-armv7-3.1.33" "$DEST/.new-$$"
  mv "$DEST/.new-$$/androidfs" "$DEST/androidfs"
  rm -rf "$DEST/.new-$$" "$TMP"
  echo "اتفك واتحط في $DEST/androidfs"
else
  echo "المحرك موجود - هحدّث الإعدادات والسكربتات بس (لنسخة متحققة من الأول: sh install.sh --fresh)"
fi

VER=$(cat "$DEST/androidfs/acestream.engine/engine_version.json" 2>/dev/null)
echo "نسخة المحرك: ${VER:-مش معروف}"

echo "== الإعدادات =="
TOKEN=$(od -An -N16 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
[ -z "$TOKEN" ] && TOKEN="malaab$(date +%s)"

cat > "$DEST/androidfs/acestream.engine/acestream.conf" <<EOCONF
--client-console
--login
re.place@me
--password
ReplaceMe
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
[ -d "$ROOTFS" ] || { echo "المحرك مش متثبت هنا - شغّل install.sh الأول"; exit 1; }

listen_state() {
  awk 'FNR==1 {next}
    { split($2,a,":"); if (a[2]!="1ADE") next; seen=1;
      if (a[1]=="0100007F" || a[1]=="00000000000000000000000001000000") ok=1; else bad=1 }
    END { if (!seen) print 0; else if (bad) print 2; else print 1 }' \
    /proc/net/tcp /proc/net/tcp6 2>/dev/null
}

[ -f "$ACEHOME/stop.sh" ] && sh "$ACEHOME/stop.sh" >/dev/null 2>&1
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
    sleep 5; break
  fi
  sleep 1
  i=$((i+1))
done

if [ $i -ge 40 ]; then
  echo "المحرك ماردش على 6878 - بص في اللوج: $LOG"
  exit 1
fi

STATE=$(listen_state 2>/dev/null || echo 0)
case "$STATE" in
  1) echo "المحرك شغال، والتحكم (بورت 6878) مقفول على الشاشة نفسها (127.0.0.1) بس." ;;
  2) echo "تحذير: المحرك شغال بس التحكم (6878) مفتوح على الشبكة كمان."
     echo "اقفله: sh $ACEHOME/stop.sh - وابعت الرسالة دي للباني." ;;
  *) echo "المحرك شغال، بس مش قادر أتأكد من قفل 6878 (مفيش /proc/net/tcp)." ;;
esac
echo "اللوج: $LOG"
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

cat > "$DEST/status.sh" <<'EOSTATUS'
#!/bin/sh
ACEHOME="$(cd "$(dirname "$0")" && pwd)"
ROOTFS="$ACEHOME/androidfs"
PID=$(ps w 2>/dev/null | grep 'acestream\.engine/python/bin/python' | grep -v grep | awk '{print $1}' | head -1)
[ -z "$PID" ] && echo "المحرك: واقف" || echo "المحرك: شغال (PID $PID)"
STATE=$(awk 'FNR==1 {next} { split($2,a,":"); if (a[2]!="1ADE") next; seen=1;
  if (a[1]=="0100007F" || a[1]=="00000000000000000000000001000000") ok=1; else bad=1 }
  END { if (!seen) print 0; else if (bad) print 2; else print 1 }' /proc/net/tcp /proc/net/tcp6 2>/dev/null)
case "$STATE" in
  1) echo "بورت 6878: مقفول على 127.0.0.1 بس" ;;
  2) echo "بورت 6878: مفتوح على الشبكة (المفروض ميحصلش)" ;;
  *) echo "بورت 6878: مش سامع / مش معروف" ;;
esac
if command -v wget >/dev/null 2>&1; then
  V=$(wget -q -O - "http://127.0.0.1:6878/webui/api/service?method=get_version" 2>/dev/null)
elif command -v curl >/dev/null 2>&1; then
  V=$(curl -s "http://127.0.0.1:6878/webui/api/service?method=get_version" 2>/dev/null)
fi
echo "النسخة: ${V:-مش معروف}"
[ -f /var/lib/webosbrew/init.d/acestream ] && echo "التشغيل التلقائي: مفعّل" || echo "التشغيل التلقائي: مقفول"
echo "اللوج: $ACEHOME/acestream.log"
EOSTATUS

cat > "$DEST/autostart-on.sh" <<'EOON'
#!/bin/sh
ACEHOME="$(cd "$(dirname "$0")" && pwd)"
INITD=/var/lib/webosbrew/init.d
mkdir -p "$INITD"
cat > "$INITD/acestream" <<EOI
#!/bin/sh
$ACEHOME/start.sh >/dev/null 2>&1 &
exit 0
EOI
chmod +x "$INITD/acestream"
echo "التشغيل التلقائي اتفعّل: المحرك هيقوم لوحده مع البوت."
EOON

cat > "$DEST/autostart-off.sh" <<'EOOFF'
#!/bin/sh
rm -f /var/lib/webosbrew/init.d/acestream
echo "التشغيل التلقائي اتقفل: المحرك مش هيقوم لوحده مع البوت."
EOOFF

cat > "$DEST/uninstall.sh" <<'EOUNIN'
#!/bin/sh
ACEHOME="$(cd "$(dirname "$0")" && pwd)"
[ -f "$ACEHOME/stop.sh" ] && sh "$ACEHOME/stop.sh" >/dev/null 2>&1
rm -f /var/lib/webosbrew/init.d/acestream
cd /
rm -rf "$ACEHOME"
echo "اتمسح كل حاجة: المحرك + اللوج + التشغيل التلقائي."
EOUNIN

chmod +x "$DEST/start.sh" "$DEST/stop.sh" "$DEST/status.sh" "$DEST/autostart-on.sh" "$DEST/autostart-off.sh" "$DEST/uninstall.sh"

echo "== التشغيل التلقائي =="
case "$AUTOSTART" in
  on)  sh "$DEST/autostart-on.sh" ;;
  off) sh "$DEST/autostart-off.sh" ;;
  *)   if [ -f "$INITD/acestream" ]; then echo "زي ما هو: مفعّل (لإلغائه: sh $DEST/autostart-off.sh)"; else echo "زي ما هو: مقفول (اختياري: sh $DEST/autostart-on.sh)"; fi ;;
esac

echo ""
echo "== خلص التثبيت =="
echo "تشغيل:        sh $DEST/start.sh"
echo "إيقاف:        sh $DEST/stop.sh"
echo "حالة:         sh $DEST/status.sh"
echo "تلقائي:       sh $DEST/autostart-on.sh  /  sh $DEST/autostart-off.sh"
echo "مسح كامل:     sh $DEST/uninstall.sh"
echo "التحكم على 127.0.0.1:6878 بس - التطبيق بيكلمه من الشاشة نفسها."
