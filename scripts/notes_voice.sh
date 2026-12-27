#!/usr/bin/env bash
# Records a note with the microphone and prints the transcript.
# Usage: notes_voice.sh start|stop|cancel
set -u
umask 077
export PATH="$HOME/.local/bin:$PATH"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VOICE_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/caelestia-notes-voice"
PID_FILE="$VOICE_DIR/recorder.pid"
AUDIO_FILE="$VOICE_DIR/recording.wav"
mkdir -p "$VOICE_DIR" || exit 1
chmod 700 "$VOICE_DIR"

recorder_running() {
    [[ "${PID:-}" =~ ^[0-9]+$ ]] && kill -0 "$PID" 2>/dev/null || return 1
    [[ -r "/proc/$PID/stat" ]] || return 1
    [[ $(awk '{print $3}' "/proc/$PID/stat" 2>/dev/null) != Z ]] || return 1
    # Never signal an unrelated process after a stale PID is reused.
    grep -Fzq -- "$AUDIO_FILE" "/proc/$PID/cmdline" 2>/dev/null
}

stop_recorder() {
    PID=$(cat "$PID_FILE" 2>/dev/null || true)
    if recorder_running; then
        kill -INT "$PID" 2>/dev/null || true
        # The recorder belongs to an earlier process, so poll its exit to let
        # libsndfile finish the WAV header.
        for ((attempt=0; attempt<60; attempt++)); do
            recorder_running || break
            sleep 0.05
        done
        if recorder_running; then
            kill -TERM "$PID" 2>/dev/null || true
            sleep 0.2
        fi
    fi
    if recorder_running; then
        return 1
    fi
    rm -f "$PID_FILE"
    return 0
}

case "${1:-}" in
start)
    exec 9>"$VOICE_DIR/lock"
    flock -n 9 || { echo 'A recording is already running.' >&2; exit 1; }
    PID=$(cat "$PID_FILE" 2>/dev/null || true)
    if recorder_running; then
        echo 'A recording is already running.' >&2
        exit 1
    fi
    rm -f "$PID_FILE" "$AUDIO_FILE"
    if ! command -v pw-record >/dev/null; then
        echo 'Microphone unavailable. pw-record is not installed.' >&2
        exit 1
    fi
    if wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null | grep -q MUTED; then
        echo 'Microphone is muted. Unmute it, then record again.' >&2
        exit 1
    fi
    # Ten-minute cap prevents an abandoned recording from growing indefinitely.
    pw-record --channels 1 --rate 16000 --format s16 --sample-count 9600000 \
        "$AUDIO_FILE" >/dev/null 2>"$VOICE_DIR/recorder.log" 9>&- &
    PID=$!
    printf '%s\n' "$PID" > "$PID_FILE"
    sleep 0.1
    if ! recorder_running; then
        rm -f "$PID_FILE" "$AUDIO_FILE"
        echo 'Microphone unavailable. Check the input device in audio settings.' >&2
        exit 1
    fi
    exit 0
    ;;
stop)
    exec 9>"$VOICE_DIR/lock"
    flock -n 9 || { echo 'A recording is still stopping.' >&2; exit 1; }
    PID=$(cat "$PID_FILE" 2>/dev/null || true)
    if ! recorder_running; then
        rm -f "$PID_FILE"
        echo 'No recording is running.' >&2
        exit 1
    fi
    if ! stop_recorder; then
        echo 'Recording could not stop. Try again.' >&2
        exit 1
    fi
    trap 'rm -f "$AUDIO_FILE"' EXIT
    if [[ ! -s "$AUDIO_FILE" ]]; then
        echo 'No speech was recorded.' >&2
        exit 1
    fi
    if ! TEXT=$(python3 "$SCRIPT_DIR/voice_transcribe.py" "$AUDIO_FILE" 2>"$VOICE_DIR/error"); then
        ERROR=$(cat "$VOICE_DIR/error" 2>/dev/null)
        echo "${ERROR:-Transcription failed. Try again.}" >&2
        exit 1
    fi
    if [[ -z "$TEXT" ]]; then
        echo 'No speech detected. Check the microphone and try again.' >&2
        exit 1
    fi
    printf '%s\n' "$TEXT"
    ;;
cancel)
    stop_recorder || true
    rm -f "$AUDIO_FILE"
    ;;
*)
    echo "Usage: notes_voice.sh start|stop|cancel" >&2
    exit 2
    ;;
esac
