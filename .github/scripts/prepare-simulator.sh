#!/usr/bin/env bash
# CI에서 테스트할 iOS 시뮬레이터를 준비하고 UDID를 출력합니다 (#154).
#
# GitHub Actions의 macos 러너 중 일부에 필요한 iOS 시뮬레이터 런타임이 없어
# "Unable to find a device matching the provided destination specifier"(exit 70)로 테스트가 실패했습니다.
# - 런타임이 있으면 확인만 하고 넘어갑니다.
# - 런타임이 없으면 요청한 버전의 iOS 플랫폼을 내려받습니다.
# - 버전은 정확히 일치하는 런타임을 먼저 고르고, 없으면 같은 버전의 패치 판(26.2.1 등) 중 가장 높은 것을 고릅니다.
# - 요청한 기기를 지원하는 런타임만 고릅니다. 이미지에 특정 기기 전용 런타임(iOS-27-2-iPhone19-4 등)이
#   같은 버전으로 함께 있으면, 그것을 골랐을 때 "Incompatible device"(exit 147)로 실패했습니다 (#172).
# - 기기가 없으면 새로 만듭니다.
#
# 사용법: prepare-simulator.sh <iOS 버전> <기기 이름>   예) prepare-simulator.sh 26.2 "iPhone 17"
# 표준 출력의 마지막 줄이 UDID입니다. 진행 기록은 표준 오류로 남깁니다.
set -euo pipefail

OS_VERSION="${1:?iOS 버전이 필요합니다(예: 26.2)}"
DEVICE_NAME="${2:?기기 이름이 필요합니다(예: iPhone 17)}"

log() { echo "[prepare-simulator] $*" >&2; }

# 실패하면 원인을 알 수 있게 지금 있는 런타임과 기기를 남긴다.
on_error() {
  log "시뮬레이터를 준비하지 못했습니다. 사용 가능한 런타임과 기기:"
  xcrun simctl list runtimes >&2 || true
  xcrun simctl list devices available >&2 || true
}
trap on_error ERR

runtime_id() {
  xcrun simctl list runtimes -j | python3 -c '
import json, sys
version, name = sys.argv[1], sys.argv[2]
candidates = [
    runtime for runtime in json.load(sys.stdin)["runtimes"]
    if runtime.get("platform") == "iOS" and runtime.get("isAvailable")
    and (runtime.get("version") == version or runtime.get("version", "").startswith(version + "."))
    and any(device.get("name") == name for device in runtime.get("supportedDeviceTypes", []))
]
def key(runtime):
    exact = runtime["version"] == version
    patch = tuple(int(part) for part in runtime["version"].split(".") if part.isdigit())
    return (exact, patch)
if candidates:
    print(max(candidates, key=key)["identifier"])
' "$OS_VERSION" "$DEVICE_NAME"
}

device_udid() {
  xcrun simctl list devices available -j | python3 -c '
import json, sys
runtime, name = sys.argv[1], sys.argv[2]
for device in json.load(sys.stdin)["devices"].get(runtime, []):
    if device.get("name") == name and device.get("isAvailable", True):
        print(device["udid"])
        break
' "$1" "$DEVICE_NAME"
}

RUNTIME_ID="$(runtime_id)"
if [ -z "$RUNTIME_ID" ]; then
  log "iOS $OS_VERSION 런타임이 없어 내려받습니다. 몇 분 걸릴 수 있습니다."
  xcodebuild -downloadPlatform iOS -buildVersion "$OS_VERSION" >&2
  RUNTIME_ID="$(runtime_id)"
fi
if [ -z "$RUNTIME_ID" ]; then
  log "내려받은 뒤에도 iOS $OS_VERSION 런타임을 찾지 못했습니다. 선택된 Xcode 버전을 확인하세요."
  on_error
  exit 1
fi
log "런타임: $RUNTIME_ID"

UDID="$(device_udid "$RUNTIME_ID")"
if [ -z "$UDID" ]; then
  DEVICE_TYPE="com.apple.CoreSimulator.SimDeviceType.${DEVICE_NAME// /-}"
  log "$DEVICE_NAME 기기가 없어 만듭니다($DEVICE_TYPE)."
  UDID="$(xcrun simctl create "$DEVICE_NAME" "$DEVICE_TYPE" "$RUNTIME_ID")"
fi
log "기기: $DEVICE_NAME ($UDID)"
echo "$UDID"
