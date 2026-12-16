#!/bin/bash
# Mio ER20 Wi-Fi 確認スクリプト (macOS / MacBook Air 用)
#
# 読み取り専用。カメラの設定変更・削除・初期化は一切しない。
#   使うのは CGI の action=get / action=dir、ファイルの HEAD と一部 GET、RTSP の再生確認だけ。
#   Wi-Fi のパスワードを返す Net.* プロパティは読まない。
#
# 使い方:
#   1. 家で(ネットがあるうちに)  brew install ffmpeg
#   2. 車で ER20 の Wi-Fi を有効にし、Mac をその Wi-Fi に参加させる
#   3. ターミナルで  bash ~/Downloads/er20_check.sh
#      (カメラの IP が分かっていれば  bash er20_check.sh 192.72.1.1)
#   4. デスクトップにできる er20-check-日時.zip を送る
#
# 所要時間: 2〜4 分。途中で Ctrl+C しても、そこまでの結果は残る。

set -u
export LC_ALL=C

IFACE="${IFACE:-en0}"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT="$HOME/Desktop/er20-check-$STAMP"
mkdir -p "$OUT"
LOG="$OUT/log.txt"
SUMMARY="$OUT/summary.txt"
: > "$SUMMARY"

log()  { echo "$*" | tee -a "$LOG"; }
note() { echo "$*" | tee -a "$LOG" >> "$SUMMARY"; }
sec()  { log ""; log "===== $* ====="; }

# macOS には timeout コマンドがないので perl で代用
with_timeout() { local t="$1"; shift; perl -e 'alarm shift; exec @ARGV' "$t" "$@"; }

UA="er20-check/1.0"
http() {  # http <url> <outfile> [extra curl args...]  → HTTP/1.0、ヘッダー込みで保存
  local url="$1" out="$2"; shift 2
  curl -0 -s -S -i -A "$UA" --connect-timeout 4 --max-time 15 "$@" "$url" -o "$out" 2>>"$LOG"
}
cgi_get() {  # cgi_get <property>  → 本文を標準出力
  local f="$OUT/cgi/get_$(echo "$1" | tr -c 'A-Za-z0-9._-' '_').txt"
  http "http://$CAM/cgi-bin/Config.cgi?action=get&property=$1" "$f"
  # ヘッダーを除いた本文
  sed '1,/^\r\{0,1\}$/d' "$f" 2>/dev/null | tr -d '\r'
}

log "ER20 check  $STAMP"
log "macOS: $(sw_vers -productVersion 2>/dev/null)  機種: $(sysctl -n hw.model 2>/dev/null)"
mkdir -p "$OUT/cgi" "$OUT/rtsp" "$OUT/files"

# ---------- 1. ネットワーク ----------
sec "1. ネットワーク ($IFACE)"
ipconfig getpacket "$IFACE" > "$OUT/dhcp.txt" 2>&1
MYIP="$(ipconfig getifaddr "$IFACE" 2>/dev/null)"
ROUTER="$(ipconfig getoption "$IFACE" router 2>/dev/null)"
SSID="$(ipconfig getsummary "$IFACE" 2>/dev/null | awk -F' : ' '/ SSID :/{print $2; exit}')"
note "Mac の IP: ${MYIP:-なし}  ルーター: ${ROUTER:-なし}  SSID: ${SSID:-取得できず}"
if [ -z "$MYIP" ]; then
  note "!! $IFACE に IP がありません。ER20 の Wi-Fi に参加してから再実行してください。"
fi

# ---------- 2. カメラ IP の特定 ----------
sec "2. カメラ IP の特定"
CANDS="${1:-} $ROUTER 192.72.1.1 192.168.0.1 192.168.1.254 192.168.1.1 192.168.42.1"
CAM=""
for ip in $CANDS; do
  [ -z "$ip" ] && continue
  if curl -0 -s -o /dev/null --connect-timeout 2 --max-time 4 "http://$ip/"; then
    CAM="$ip"; break
  fi
  log "  $ip: 応答なし"
done
if [ -z "$CAM" ]; then
  note "!! カメラが見つかりません(候補: $CANDS)。"
  CAM="${ROUTER:-192.72.1.1}"
  note "   以降は $CAM に対して試します。"
else
  note "カメラ IP: $CAM"
fi

sec "ポート確認"
for p in 80 554 3333 8080 8192; do
  if nc -z -G 2 "$CAM" "$p" >/dev/null 2>&1; then note "  port $p: 開"; else log "  port $p: 閉"; fi
done

# ---------- 3. 方式の判定 ----------
sec "3. 方式の判定"
http "http://$CAM/cgi-bin/Config.cgi?action=get&property=status" "$OUT/cgi/status.txt"
SERVER="$(grep -i '^Server:' "$OUT/cgi/status.txt" 2>/dev/null | head -1 | tr -d '\r')"
note "Server ヘッダー: ${SERVER:-なし}"
STATUS_BODY="$(sed '1,/^\r\{0,1\}$/d' "$OUT/cgi/status.txt" 2>/dev/null | tr -d '\r' | head -5)"
log "status 応答:"; log "$STATUS_BODY"
KIND="unknown"
if echo "$STATUS_BODY" | head -2 | grep -q '^OK$'; then
  KIND="ait"
  note "方式: AIT 系 CGI(MiVue 866 / Rider DC Pro と同じ)"
else
  http "http://$CAM/?custom=1&cmd=3012" "$OUT/cgi/novatek_3012.txt"
  if grep -qi '<Function>' "$OUT/cgi/novatek_3012.txt" 2>/dev/null; then
    KIND="novatek"
    note "方式: Novatek 系(?custom=1&cmd=...)"
  else
    note "方式: 判定できず(AIT 系の status にも Novatek 系の cmd にも応答なし)"
  fi
fi
http "http://$CAM/" "$OUT/cgi/root.txt"

# ---------- 4. 機能の読み取り ----------
if [ "$KIND" = "ait" ]; then
  sec "4. 機能の読み取り(get のみ)"
  for prop in \
    Vendor.DeviceInfo.Version.Firmware \
    Vendor.DeviceInfo.LiveView \
    Vendor.DeviceInfo.SupportMjpegStream \
    Vendor.DeviceInfo.SupportPlaybackPreview \
    Vendor.DeviceInfo.1080P \
    Camera.Menu.UIMode \
    Camera.Menu.VideoRes \
    Camera.Menu.SD0 \
    Camera.Preview.Source.1.Camid ; do
    v="$(cgi_get "$prop" | grep -v '^[0-9]*$' | grep -v '^OK$' | head -3 | tr '\n' ' ')"
    note "  $prop → ${v:-(空)}"
  done
  # 設定の一覧(XML の場合あり)
  http "http://$CAM/cgi-bin/Config.cgi?action=get&property=Camera.Menu.Property" "$OUT/cgi/menu_property.txt"
fi
if [ "$KIND" = "novatek" ]; then
  sec "4. 機能の読み取り(Novatek)"
  for c in 3012 3014 3016 3017; do
    http "http://$CAM/?custom=1&cmd=$c" "$OUT/cgi/novatek_$c.txt"
  done
  note "  Novatek 応答は cgi/novatek_*.txt に保存"
fi

# ---------- 5. ファイル一覧と取得 ----------
sec "5. ファイル一覧"
FIRST=""
if [ "$KIND" = "ait" ]; then
  for cat in Normal Event Parking Photo; do
    f="$OUT/cgi/dir_$cat.xml"
    http "http://$CAM/cgi-bin/Config.cgi?action=dir&property=$cat&format=all&count=8&from=0" "$f"
    n="$(grep -o '<name>' "$f" 2>/dev/null | wc -l | tr -d ' ')"
    note "  $cat: ${n:-0} 件(先頭 8 件まで)"
    if [ "$cat" = "Normal" ] && [ "${n:-0}" -gt 0 ]; then
      grep -o '<name>[^<]*</name>' "$f" | sed 's/<[^>]*>//g' | sed 's/^/    /' | tee -a "$LOG" >> "$SUMMARY"
    fi
    if [ -z "$FIRST" ]; then
      FIRST="$(grep -o '<name>[^<]*\.MP4</name>' "$f" 2>/dev/null | head -1 | sed 's/<[^>]*>//g')"
    fi
  done
  # リア用の別一覧(アプリ内に記述あり。未対応なら Document Not Found 等)
  http "http://$CAM/cgi-bin/Config.cgi?action=reardir&property=Normal&format=all&count=8&from=0" "$OUT/cgi/reardir_Normal.xml"
  note "  reardir: $(grep -o '<name>' "$OUT/cgi/reardir_Normal.xml" 2>/dev/null | wc -l | tr -d ' ') 件"
elif [ "$KIND" = "novatek" ]; then
  http "http://$CAM/?custom=1&cmd=3015" "$OUT/cgi/novatek_3015_filelist.xml"
fi

if [ -n "$FIRST" ]; then
  sec "ファイル取得テスト: $FIRST"
  curl -0 -s -S -I -A "$UA" --connect-timeout 4 --max-time 15 "http://$CAM$FIRST" > "$OUT/files/head.txt" 2>>"$LOG"
  note "  HEAD: $(head -1 "$OUT/files/head.txt" | tr -d '\r')  $(grep -i '^Content-Length' "$OUT/files/head.txt" | tr -d '\r')"
  # 先頭 8MB だけ取得して速度と Range 対応を見る
  W="$(curl -0 -s -S -A "$UA" -r 0-8388607 --connect-timeout 4 --max-time 60 \
        -o "$OUT/files/sample_head.mp4" -D "$OUT/files/range_headers.txt" \
        -w '%{http_code} %{size_download} %{speed_download}' "http://$CAM$FIRST" 2>>"$LOG")"
  set -- $W
  note "  Range 取得: HTTP ${1:-?}  ${2:-0} bytes  $(awk -v s="${3:-0}" 'BEGIN{printf "%.1f Mbps", s*8/1e6}')"
  [ "${1:-}" = "206" ] && note "  → Range(途中から取得)対応" || note "  → Range 非対応の可能性(200 なら全体を返している)"
  # 同名の NMEA(GPS)の有無だけ確認
  NMEA="${FIRST%.*}.NMEA"
  c="$(curl -0 -s -o /dev/null -I -w '%{http_code}' --connect-timeout 4 --max-time 10 "http://$CAM$NMEA" 2>>"$LOG")"
  note "  NMEA 付属: HTTP $c ($NMEA)"
  if command -v ffprobe >/dev/null 2>&1; then
    ffprobe -hide_banner "$OUT/files/sample_head.mp4" > "$OUT/files/sample_ffprobe.txt" 2>&1
    grep -E 'Stream #' "$OUT/files/sample_ffprobe.txt" | sed 's/^/    /' | tee -a "$LOG" >> "$SUMMARY"
  fi
else
  note "  取得テスト用の MP4 が見つからず"
fi

# ---------- 6. ライブ映像(RTSP) ----------
sec "6. ライブ映像(RTSP)"
if ! command -v ffprobe >/dev/null 2>&1; then
  note "!! ffprobe がありません(brew install ffmpeg)。RTSP は OPTIONS だけ確認します。"
fi
# OPTIONS(ffmpeg なしでも可)
printf 'OPTIONS rtsp://%s/ RTSP/1.0\r\nCSeq: 1\r\nUser-Agent: %s\r\n\r\n' "$CAM" "$UA" \
  | nc -G 3 -w 3 "$CAM" 554 > "$OUT/rtsp/options.txt" 2>&1
note "  OPTIONS: $(head -1 "$OUT/rtsp/options.txt" | tr -d '\r')"
LIVE_OK=""
if command -v ffprobe >/dev/null 2>&1; then
  for path in liveRTSP/av4 liveRTSP/av5 liveRTSP/av6 liveRTSP/av7 liveRTSP/av1 liveRTSP/av2 liveRTSP/av3 live; do
    url="rtsp://$CAM/$path"
    f="$OUT/rtsp/$(echo "$path" | tr '/' '_').txt"
    with_timeout 12 ffprobe -hide_banner -rtsp_transport tcp -timeout 5000000 "$url" > "$f" 2>&1
    if grep -q 'Stream #' "$f"; then
      note "  $url → 映像あり: $(grep 'Video:' "$f" | head -1 | sed 's/^ *//')"
      [ -z "$LIVE_OK" ] && LIVE_OK="$url"
    else
      note "  $url → なし ($(grep -v '^ *$' "$f" | tail -1 | sed "s|^.*$CAM[^:]*: *||" | cut -c1-80))"
    fi
  done
  if [ -n "$LIVE_OK" ]; then
    sec "ライブ 10 秒録画: $LIVE_OK"
    with_timeout 25 ffmpeg -hide_banner -loglevel warning -rtsp_transport tcp -i "$LIVE_OK" \
      -t 10 -c copy "$OUT/rtsp/live_10s.mp4" >> "$LOG" 2>&1
    [ -s "$OUT/rtsp/live_10s.mp4" ] && note "  rtsp/live_10s.mp4 を保存" || note "  録画できず"
  fi
fi

# ---------- まとめ ----------
sec "まとめ"
note "最後に status をもう一度: $(cgi_get status | head -2 | tr '\n' ' ')"
( cd "$HOME/Desktop" && zip -qr "er20-check-$STAMP.zip" "er20-check-$STAMP" -x '*/sample_head.mp4' )
echo
echo "---------------- summary ----------------"
cat "$SUMMARY"
echo "-----------------------------------------"
echo "結果: $OUT"
echo "送るファイル: $HOME/Desktop/er20-check-$STAMP.zip"
echo "(zip に Wi-Fi パスワードは入りません。ライブ 10 秒映像が入る場合は車外が映ります)"
