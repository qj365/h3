#!/usr/bin/env bash
#
# install-mickmumpitz-h3.sh - Cai dat DUNG cac thanh phan cua bo workflow "Make your own AI"
# (Mickmumpitz MiniMax H3):
#   H3-IMAGE, H3-VIDEO, H3-VOICE, H3-UPSCALE, H3-UPSCALE-RTX4K  (+ H3-TURNAROUND neu WITH_TURNAROUND=1)
#
# Chay SAU khi da cai ComfyUI. Chay 1 lenh, khong can tao file:
#
#   bash <(curl -fsSL https://raw.githubusercontent.com/qj365/h3/main/install-mickmumpitz-h3.sh)
#
# Script cai:
#   - Cap nhat ComfyUI len ban moi nhat (workflow can ComfyUI >= 0.37.0)
#   - Custom node: KJNodes, Mickmumpitz Nodes, rgthree-comfy, MMH3 Ultimate Upscale,
#                  NVIDIA RTX nodes (chi cho H3-UPSCALE-RTX4K)
#   - Model (dung theo ghi chu "download" trong 6 workflow, deu nam o thu muc goc, KHONG co h3/):
#       diffusion_models : minimax_h3_ref2va_pruned_int8_convrot            (21 GB)
#       text_encoders    : qwen3vl_32b_minimax_h3_nvfp4_awq                 (15.7 GB)
#       vae              : minimax_h3_video_vae_fp16 + minimax_h3_audio_vae_fp32 (0.6 GB)
#       loras            : minimax_h3_turbo_v4_step600_ema_pruned_comfyui (620 MB)
#                          (+ minimax_h3_flf2v_lora_v1 155 MB, Orbit LoRA, chi khi WITH_TURNAROUND=1)
#       upscale_models   : RealESRGAN_x2.pth (64 MB)
#       model_patches    : minimax_h3_fun_controlnet_union_2.0_pruned_int8_convrot (4.2 GB, VIDEO REFERENCE)
#   - 5 workflow (6 neu WITH_TURNAROUND=1) vao user/default/workflows/MickmumpitzH3
#
# Bien moi truong (deu tuy chon):
#   COMFY_DIR=/workspace/ComfyUI   Thu muc ComfyUI (mac dinh: tu tim)
#   UPDATE_COMFY=0                 Bo qua buoc cap nhat ComfyUI
#   WITH_RTX=0                     Bo qua node NVIDIA RTX (khong co GPU RTX / khong dung RTX 4K)
#   WITH_CONTROLNET=0              Bo qua controlnet 4.5 GB (khong dung VIDEO REFERENCE)
#   WITH_TURNAROUND=1              Cai them workflow H3-TURNAROUND + Orbit LoRA (mac dinh: khong cai)
#   RESTART=1                      Tu khoi dong lai ComfyUI sau khi cai xong (chi khi khong co job dang chay)
#   FORCE=1                        Ghi de workflow neu da co (mac dinh: bo qua file da co)
#   VERIFY=0                       Bo qua kiem tra sha256 sau khi tai
#   JOBS=3                         So file model tai song song (mac dinh: 3)
#   CONN=16                        So ket noi aria2c cho moi file, 1-16 (mac dinh: 16)
#   H3_REF=main                    Nhanh cua repo qj365/h3
#   DRY_RUN=1                      Chi liet ke, khong tai
#   HF_TOKEN=hf_xxx                Token Hugging Face neu can
#
# Luu y: ref2va int8_convrot can PyTorch cu130.
# Neu da chay install-minimax-h3.sh truoc do, file model trung ten o thu muc con h3/ duoc dung lai
# (hard link, khong ton them dung luong, khong tai lai).
#

set -Eeuo pipefail

# COMFY_DIR duoc xu ly o phan "tim ComfyUI" ben duoi
UPDATE_COMFY="${UPDATE_COMFY:-1}"
WITH_RTX="${WITH_RTX:-1}"
WITH_CONTROLNET="${WITH_CONTROLNET:-1}"
WITH_TURNAROUND="${WITH_TURNAROUND:-0}"
RESTART="${RESTART:-0}"
FORCE="${FORCE:-0}"
VERIFY="${VERIFY:-1}"
H3_REF="${H3_REF:-main}"
JOBS="${JOBS:-3}"
CONN="${CONN:-16}"
[[ "$CONN" =~ ^([1-9]|1[0-6])$ ]] || CONN=16   # aria2c chi cho toi da 16
DRY_RUN="${DRY_RUN:-0}"

HF="https://huggingface.co/Comfy-Org/MiniMax-H3/resolve/main"
DR="https://huggingface.co/drbaph/MiniMax-H3-Turbo-Lora-ComfyUI/resolve/main"
PD="https://huggingface.co/pablodawson/MiniMax-H3-360-Orbit-LoRA/resolve/main"
RE="https://huggingface.co/ai-forever/Real-ESRGAN/resolve/main"
H3_RAW="https://raw.githubusercontent.com/qj365/h3/${H3_REF}"

# ten-thu-muc|url git  (thu muc nay la ten tren github; neu da co ban cai bang Manager thi dung lai)
NODES=(
  "ComfyUI-KJNodes|https://github.com/kijai/ComfyUI-KJNodes.git"
  "ComfyUI-Mickmumpitz-Nodes|https://github.com/mickmumpitz/ComfyUI-Mickmumpitz-Nodes.git"
  "rgthree-comfy|https://github.com/rgthree/rgthree-comfy.git"
  "Comfyui-MMH3-UltimateUpscale|https://github.com/bbaudio-2025/Comfyui-MMH3-UltimateUpscale.git"
)
RTX_NODE="ComfyUI_Nvidia_VFX_Nodes|https://github.com/Comfy-Org/ComfyUI_Nvidia_VFX_Nodes.git"

log()  { printf '\033[1;34m[*]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m[+]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

trap 'die "Loi tai dong $LINENO"' ERR

# ---------- tim ComfyUI ----------

is_comfy() { [[ -f "$1/main.py" ]] && [[ -d "$1/comfy" ]]; }

find_comfy() {
  local c

  # 1. Nguoi dung chi dinh ro -> ton trong tuyet doi
  if [[ -n "${COMFY_DIR_SET:-}" ]]; then
    is_comfy "$COMFY_DIR" && { echo "$COMFY_DIR"; return 0; }
    return 1
  fi

  # 2. Cac vi tri hay gap
  for c in "$HOME/ComfyUI" "$PWD/ComfyUI" "$PWD" \
           /workspace/ComfyUI /opt/ComfyUI /root/ComfyUI \
           /content/ComfyUI /data/ComfyUI /app/ComfyUI \
           "$HOME/comfy/ComfyUI" /workspace/comfy/ComfyUI; do
    is_comfy "$c" && { echo "$c"; return 0; }
  done

  # 3. Suy tu tien trinh dang chay
  local pid_main
  pid_main="$(ps -eo args= 2>/dev/null | grep -m1 '[m]ain\.py' || true)"
  if [[ -n "$pid_main" ]]; then
    local p; p="$(echo "$pid_main" | grep -o '[^ ]*main\.py' | head -1)"
    [[ -n "$p" ]] && { p="$(dirname "$p")"; is_comfy "$p" && { echo "$p"; return 0; }; }
  fi

  # 4. Quet dia, gioi han do sau de khong treo
  for base in "$HOME" /workspace /opt /data /mnt; do
    [[ -d "$base" ]] || continue
    c="$(find "$base" -maxdepth 4 -name main.py -type f 2>/dev/null \
         | while read -r f; do
             d="$(dirname "$f")"; is_comfy "$d" && { echo "$d"; break; }
           done | head -1)"
    [[ -n "$c" ]] && { echo "$c"; return 0; }
  done

  return 1
}

# Ghi nhan neu nguoi dung tu dat COMFY_DIR
[[ -n "${COMFY_DIR+x}" ]] && COMFY_DIR_SET=1
COMFY_DIR="${COMFY_DIR:-$HOME/ComfyUI}"

if ! is_comfy "$COMFY_DIR"; then
  log "Dang tim ComfyUI..."
  FOUND="$(find_comfy || true)"
  if [[ -n "$FOUND" ]]; then
    COMFY_DIR="$FOUND"
    ok "Tim thay: $COMFY_DIR"
  else
    die "Khong tim thay ComfyUI.
Da thu: ~/ComfyUI, ./ComfyUI, /workspace, /opt, /root, /content, /data, /app
Chi dinh thu cong: COMFY_DIR=/duong/dan/ComfyUI ./install-mickmumpitz-h3.sh"
  fi
fi

ok "ComfyUI: $COMFY_DIR"

PY="python3"
[[ -x "$COMFY_DIR/venv/bin/python" ]] && PY="$COMFY_DIR/venv/bin/python"

# ---------- PyTorch (ref2va int8_convrot can cu130) ----------

TORCH_VER=""
$PY -c 'import torch' 2>/dev/null && TORCH_VER="$($PY -c 'import torch; print(torch.__version__)' 2>/dev/null)"
if [[ -z "$TORCH_VER" ]]; then
  warn "Chua thay PyTorch trong $PY"
elif [[ "$TORCH_VER" == *cu13* ]]; then
  ok "PyTorch $TORCH_VER"
else
  warn "PyTorch $TORCH_VER khong phai cu130 - model int8_convrot co the khong chay"
fi

# ---------- cong cu tai ----------

if ! command -v aria2c >/dev/null 2>&1; then
  warn "Khong co aria2c - tai 1 luong, cham hon nhieu tren duong truyen xa"
  if command -v apt-get >/dev/null 2>&1 && [[ "$(id -u)" == "0" ]]; then
    log "Dang cai aria2"
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq aria2 >/dev/null 2>&1 \
      && ok "Da cai aria2c" || warn "Cai aria2 that bai, dung curl"
  fi
fi

if command -v aria2c >/dev/null 2>&1; then
  DL="aria2c"; ok "Tai bang aria2c ($CONN luong song song)"
elif command -v curl >/dev/null 2>&1; then
  DL="curl"
elif command -v wget >/dev/null 2>&1; then
  DL="wget"
else
  die "Can aria2c, curl hoac wget"
fi

LOGDIR="$(mktemp -d)"
cleanup() { if [[ -n "${LOGDIR:-}" ]]; then rm -rf "$LOGDIR"; fi; }
trap cleanup EXIT

# sha256 goc cua file LFS tren Hugging Face (header x-linked-etag); rong neu khong lay duoc
remote_sha() {
  command -v curl >/dev/null 2>&1 || return 0
  local h=()
  [[ -n "${HF_TOKEN:-}" ]] && h=(-H "Authorization: Bearer $HF_TOKEN")
  curl -sIL "${h[@]}" "$1" 2>/dev/null | tr -d '\r' \
    | awk -F': ' 'tolower($1)=="x-linked-etag"{gsub(/"/,"",$2); print $2; exit}' || true
}

# verify_file <url> <dest> : 0 = dung hoac khong kiem tra duoc, 1 = sai sha256
verify_file() {
  local url="$1" dest="$2" want got
  [[ "$VERIFY" == "1" ]] || return 0
  [[ "$dest" == *.safetensors || "$dest" == *.pth ]] || return 0
  command -v sha256sum >/dev/null 2>&1 || return 0
  [[ -e "$dest.verified" ]] && return 0
  want="$(remote_sha "$url")"
  [[ -n "$want" ]] || return 0
  log "Kiem tra sha256: $(basename "$dest") (file lon, doi chut)"
  got="$(sha256sum "$dest" | cut -d' ' -f1)"
  if [[ "$got" == "$want" ]]; then
    : > "$dest.verified"
    return 0
  fi
  return 1
}

fetch_file() {
  local url="$1" dest="$2" name dir
  name="$(basename "$dest")"; dir="$(dirname "$dest")"
  case "$DL" in
    aria2c)
      local a=()
      [[ -n "${HF_TOKEN:-}" ]] && a=(--header "Authorization: Bearer $HF_TOKEN")
      aria2c -c -x"$CONN" -s"$CONN" -k1M --console-log-level=warn --summary-interval=15 \
        "${a[@]}" -d "$dir" -o "$name" "$url" \
        || { warn "Dia: $(df -h "$dir" 2>/dev/null | awk 'NR==2{print $4" trong / "$2" ("$5" da dung)"}')"
             die "Tai that bai: $name (neu het dung luong: xoa file khong dung roi chay lai, se tiep tuc tai)"; }
      ;;
    curl)
      local h=()
      [[ -n "${HF_TOKEN:-}" ]] && h=(--header "Authorization: Bearer $HF_TOKEN")
      curl -fL --progress-bar -C - "${h[@]}" -o "$dest.part" "$url" \
        || die "Tai that bai: $name (chay lai script de tiep tuc tai)"
      mv "$dest.part" "$dest" ;;
    wget)
      local w=()
      [[ -n "${HF_TOKEN:-}" ]] && w=(--header="Authorization: Bearer $HF_TOKEN")
      wget -c "${w[@]}" -O "$dest.part" "$url" \
        || die "Tai that bai: $name (chay lai script de tiep tuc tai)"
      mv "$dest.part" "$dest" ;;
  esac
}

download() {
  local url="$1" dest="$2"
  local name dir attempt
  name="$(basename "$dest")"; dir="$(dirname "$dest")"

  if [[ "$DRY_RUN" == "1" ]]; then
    echo "    $name"
    return 0
  fi

  mkdir -p "$dir"

  # Neu v1 (install-minimax-h3.sh) da tai file nay vao thu muc con h3/ (hoac flux2/), dung lai bang
  # hard link: khong tai lai, khong ton them dung luong, workflow v1 van chay binh thuong
  if [[ ! -s "$dest" ]]; then
    local alt
    for alt in "$dir/h3/$name" "$dir/flux2/$name"; do
      if [[ -s "$alt" && ! -e "$alt.aria2" && ! -L "$alt" ]]; then
        log "Dung lai file da co: ${alt#"$COMFY_DIR"/}"
        rm -f "$dest" "$dest.aria2"
        ln "$alt" "$dest" 2>/dev/null || cp --reflink=auto "$alt" "$dest"
        [[ -e "$alt.verified" ]] && : > "$dest.verified"
        break
      fi
    done
  fi

  # aria2c tao san file day du dung luong (toan so 0) ngay tu dau; file .aria2 con ton tai
  # nghia la tai chua xong -> khong coi la "da co", de aria2c -c tiep tuc tai
  if [[ -s "$dest" && ! -e "$dest.aria2" ]]; then
    if verify_file "$url" "$dest"; then
      ok "Da co: $name ($(du -h "$dest" | cut -f1))"
      return 0
    fi
    warn "File hong (sai sha256): $name - xoa va tai lai"
    rm -f "$dest" "$dest.verified"
  fi
  [[ -e "$dest.aria2" ]] && warn "Tai do dang: $name - tiep tuc tai"

  for attempt in 1 2; do
    log "Tai: $name"
    echo x >> "$LOGDIR/total"
    fetch_file "$url" "$dest"
    if verify_file "$url" "$dest"; then
      ok "Xong: $name"
      return 0
    fi
    warn "Sai sha256 sau khi tai: $name"
    rm -f "$dest" "$dest.aria2" "$dest.verified"
  done
  die "File van sai sha256 sau 2 lan tai: $name (kiem tra mang/dia, hoac chay VERIFY=0 de bo qua)"
}

# ---------- cap nhat ComfyUI ----------

step_update() {
  if [[ "$UPDATE_COMFY" == "1" ]]; then
    echo
    log "=== Cap nhat ComfyUI ==="
    if [[ "$DRY_RUN" == "1" ]]; then
      echo "    git pull (nhanh master) + pip install -r requirements.txt"
    elif ! command -v git >/dev/null 2>&1 || [[ ! -d "$COMFY_DIR/.git" ]]; then
      warn "ComfyUI khong phai git clone (hoac thieu git) - bo qua cap nhat"
    else
      export GIT_TERMINAL_PROMPT=0
      OLD_VER="$(git -C "$COMFY_DIR" describe --tags --always 2>/dev/null || echo '?')"
      # Dang o detached HEAD (vd: checkout theo tag stable) -> chuyen ve master de lay ban moi nhat
      if [[ "$(git -C "$COMFY_DIR" rev-parse --abbrev-ref HEAD 2>/dev/null)" == "HEAD" ]]; then
        git -C "$COMFY_DIR" checkout -q master 2>/dev/null \
          || warn "Khong chuyen duoc ve nhanh master (co thay doi cuc bo?)"
      fi
      if git -C "$COMFY_DIR" pull --ff-only -q; then
        NEW_VER="$(git -C "$COMFY_DIR" describe --tags --always 2>/dev/null || echo '?')"
        if [[ "$OLD_VER" == "$NEW_VER" ]]; then
          ok "ComfyUI da la ban moi nhat ($NEW_VER)"
        else
          ok "ComfyUI: $OLD_VER -> $NEW_VER"
        fi
        if [[ -f "$COMFY_DIR/requirements.txt" ]]; then
          log "Cap nhat thu vien python cua ComfyUI (khong dong vao torch)"
          $PY -m pip install -q -r "$COMFY_DIR/requirements.txt" 2>/dev/null \
            || $PY -m pip install -q --break-system-packages -r "$COMFY_DIR/requirements.txt" \
            || warn "pip that bai - chay tay: $PY -m pip install -r $COMFY_DIR/requirements.txt"
        fi
      else
        warn "git pull that bai (co thay doi cuc bo hoac nhanh khac master?) - giu ban hien tai ($OLD_VER)"
      fi
    fi
  fi
}

# ---------- workflow ----------

fetch() {
  if command -v curl >/dev/null 2>&1; then curl -fsSL "$1"
  elif command -v wget >/dev/null 2>&1; then wget -qO- "$1"
  else return 1; fi
}

step_workflows() {
  echo
  log "=== Workflow (qj365/h3@${H3_REF}/anime) ==="
  W="$COMFY_DIR/user/default/workflows/MickmumpitzH3"

  if [[ "$DRY_RUN" == "1" ]]; then
    echo "    anime/*.json (WITH_TURNAROUND=$WITH_TURNAROUND) -> $W"
    return 0
  fi

  local TMP f n new=0 skip=0
  TMP="$(mktemp -d)"
  log "Tai https://codeload.github.com/qj365/h3/tar.gz/refs/heads/${H3_REF}"
  fetch "https://codeload.github.com/qj365/h3/tar.gz/refs/heads/${H3_REF}" \
    | tar -xz -C "$TMP" --strip-components=1 \
    || { rm -rf "$TMP"; die "Khong tai/giai nen duoc repo qj365/h3 (repo private? sai nhanh H3_REF?)"; }

  if [[ ! -d "$TMP/anime" ]]; then rm -rf "$TMP"; die "Repo khong co thu muc anime/"; fi
  mkdir -p "$W"
  while IFS= read -r -d '' f; do
    n="$(basename "$f")"
    if [[ "$WITH_TURNAROUND" != "1" && "$n" == *TURNAROUND* ]]; then continue; fi
    if [[ -e "$W/$n" && "$FORCE" != "1" ]]; then
      skip=$((skip + 1))
    else
      cp -f "$f" "$W/$n"
      new=$((new + 1))
    fi
  done < <(find "$TMP/anime" -maxdepth 1 -type f -name '*.json' -print0)
  rm -rf "$TMP"
  ok "workflow -> $W  (moi: $new, bo qua vi da co: $skip)"
}

# ---------- custom node ----------

pip_req() { # pip_req <file requirements>
  $PY -m pip install -q -r "$1" 2>/dev/null \
    || $PY -m pip install -q --break-system-packages -r "$1" \
    || warn "pip that bai - cai tay: $PY -m pip install -r $1"
}

install_node() { # install_node "<ten>|<url>"
  local name="${1%%|*}" url="${1#*|}" CN="$COMFY_DIR/custom_nodes" dir
  # Da cai bang ComfyUI Manager thi ten thu muc co the khac hoa/thuong -> tim khong phan biet hoa thuong
  dir="$(find "$CN" -maxdepth 1 -mindepth 1 -type d -iname "$name" 2>/dev/null | head -1 || true)"
  if [[ -z "$dir" ]]; then
    dir="$CN/$name"
    log "Clone $url"
    if ! git clone --depth 1 -q "$url" "$dir"; then
      rm -rf "$dir"
      warn "Clone that bai: $name - cai tay qua ComfyUI Manager"
      return 0
    fi
    ok "Da cai node: $name"
  elif [[ -d "$dir/.git" ]]; then
    log "Da co $name - cap nhat"
    git -C "$dir" pull --ff-only -q || warn "Cap nhat $name that bai, giu ban hien tai"
  else
    ok "Da co node $name (khong phai git clone, giu nguyen): $dir"
  fi
  [[ -f "$dir/requirements.txt" ]] && pip_req "$dir/requirements.txt"
  return 0
}

step_nodes() {
  echo
  log "=== Custom node ==="
  local n
  if [[ "$DRY_RUN" == "1" ]]; then
    for n in "${NODES[@]}"; do echo "    ${n#*|}"; done
    [[ "$WITH_RTX" == "1" ]] && echo "    ${RTX_NODE#*|} (+ pip nvidia-vfx)"
    return 0
  fi
  if ! command -v git >/dev/null 2>&1; then
    warn "Khong co git - bo qua custom node. Cai git roi chay lai, hoac dung ComfyUI Manager > Install Missing Custom Nodes"
    return 0
  fi
  export GIT_TERMINAL_PROMPT=0
  mkdir -p "$COMFY_DIR/custom_nodes"
  for n in "${NODES[@]}"; do install_node "$n"; done

  if [[ "$WITH_RTX" == "1" ]]; then
    install_node "$RTX_NODE"
    log "Cai nvidia-vfx (cho node RTX Video Super Resolution)"
    $PY -m pip install -q "nvidia-vfx>=0.2" --extra-index-url https://pypi.nvidia.com 2>/dev/null \
      || $PY -m pip install -q --break-system-packages "nvidia-vfx>=0.2" --extra-index-url https://pypi.nvidia.com \
      || warn "pip nvidia-vfx that bai - chay tay: $PY -m pip install 'nvidia-vfx>=0.2' --extra-index-url https://pypi.nvidia.com"
    if command -v nvidia-smi >/dev/null 2>&1; then
      local drv
      drv="$(nvidia-smi --query-gpu=driver_version --format=csv,noheader 2>/dev/null | head -1 || true)"
      if [[ -n "$drv" ]]; then
        if [[ "$(printf '%s\n570.65\n' "$drv" | sort -V | head -1)" == "570.65" ]]; then
          ok "Driver NVIDIA $drv (>= 570.65, dung cho RTX 4K)"
        else
          warn "Driver NVIDIA $drv < 570.65 - workflow H3-UPSCALE-RTX4K can driver >= 570.65 (hoac tat RTX 4K? trong workflow)"
        fi
      fi
    fi
  fi
}

M="$COMFY_DIR/models"
mkdir -p "$M"/{diffusion_models,text_encoders,vae,loras,upscale_models,model_patches} \
         "$COMFY_DIR/user/default/workflows"

# ---------- chay song song ----------
# - Chuoi A (nen): cap nhat ComfyUI -> cai custom node (tuan tu vi cung dung pip)
# - Chuoi B (nen): workflow
# - Model: tai song song toi da $JOBS file; sha256 cua file nay chay trong luc file khac van dang tai
# DRY_RUN hoac bash cu (<4.3, khong co wait -n): chay tuan tu.

PARALLEL=1
if [[ "$DRY_RUN" == "1" ]] || (( BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1] < 403 )); then
  PARALLEL=0
fi
[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || JOBS=3

bg() { # chay lenh (ham download) song song, gioi han $JOBS tien trinh
  if [[ "$PARALLEL" == "0" ]]; then "$@"; return; fi
  while (( $(jobs -pr | wc -l) >= JOBS )); do wait -n || true; done
  { ( "$@" ) || : > "$LOGDIR/fail"; } &
}

[[ "$DRY_RUN" == "1" ]] && { echo; warn "DRY_RUN=1 - chi liet ke file:"; echo; }

if [[ "$PARALLEL" == "1" ]]; then
  log "Cap nhat ComfyUI / cai custom node chay nen..."
  {
    (
      if [[ "$UPDATE_COMFY" == "1" ]]; then step_update; fi
      step_nodes
      true
    ) > "$LOGDIR/a.log" 2>&1 || : > "$LOGDIR/fail_a"
  } &
  { ( step_workflows ) > "$LOGDIR/b.log" 2>&1 || : > "$LOGDIR/fail_b"; } &
else
  if [[ "$UPDATE_COMFY" == "1" ]]; then step_update; fi
  step_workflows
  step_nodes
fi

# ---------- model ----------
# Duong dan + thu muc lay tu cac ghi chu "download" (MarkdownNote) trong chinh 6 workflow.
# Loader trong workflow goi ten file tran (khong co h3/) nen file nam o thu muc goc cua tung loai model.

echo
log "=== Model ==="
bg download "$HF/diffusion_models/minimax_h3_ref2va_pruned_int8_convrot.safetensors" \
         "$M/diffusion_models/minimax_h3_ref2va_pruned_int8_convrot.safetensors"
bg download "$HF/text_encoders/qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors" \
         "$M/text_encoders/qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors"
bg download "$HF/vae/minimax_h3_video_vae_fp16.safetensors" \
         "$M/vae/minimax_h3_video_vae_fp16.safetensors"
bg download "$HF/vae/minimax_h3_audio_vae_fp32.safetensors" \
         "$M/vae/minimax_h3_audio_vae_fp32.safetensors"

echo
log "=== LoRA ==="
bg download "$DR/minimax_h3_turbo_v4_step600_ema_pruned_comfyui.safetensors" \
         "$M/loras/minimax_h3_turbo_v4_step600_ema_pruned_comfyui.safetensors"
if [[ "$WITH_TURNAROUND" == "1" ]]; then
  bg download "$PD/minimax_h3_flf2v_lora_v1.safetensors" \
           "$M/loras/minimax_h3_flf2v_lora_v1.safetensors"
fi

echo
log "=== Upscale + model patch ==="
bg download "$RE/RealESRGAN_x2.pth" \
         "$M/upscale_models/RealESRGAN_x2.pth"
if [[ "$WITH_CONTROLNET" == "1" ]]; then
  bg download "$HF/model_patches/minimax_h3_fun_controlnet_union_2.0_pruned_int8_convrot.safetensors" \
           "$M/model_patches/minimax_h3_fun_controlnet_union_2.0_pruned_int8_convrot.safetensors"
fi

wait   # cho tat ca tien trinh nen

if [[ "$PARALLEL" == "1" ]]; then
  echo
  if [[ -s "$LOGDIR/a.log" ]]; then cat "$LOGDIR/a.log"; fi
  if [[ -s "$LOGDIR/b.log" ]]; then cat "$LOGDIR/b.log"; fi
  if [[ -e "$LOGDIR/fail_a" ]]; then warn "Buoc cap nhat ComfyUI / cai custom node co loi (xem log o tren)"; fi
  if [[ -e "$LOGDIR/fail_b" ]]; then die "Buoc tai workflow that bai"; fi
  if [[ -e "$LOGDIR/fail" ]]; then die "Co file model tai that bai (xem loi o tren). Chay lai script de tiep tuc tai."; fi
fi
TOTAL=0
if [[ -s "$LOGDIR/total" ]]; then TOTAL="$(wc -l < "$LOGDIR/total")"; fi

# ---------- khoi dong lai ComfyUI (RESTART=1) ----------
# Tim tien trinh main.py cua dung COMFY_DIR, tat no, chay lai voi cung lenh. Khong lam gi neu:
# dang co job chay/cho trong hang doi, hoac khong thay tien trinh (ComfyUI chua chay).
comfy_pid() { # pid cua tien trinh ComfyUI (main.py) thuoc COMFY_DIR; rong neu khong co
  local p cwd a
  for p in $(pgrep -f 'main\.py' 2>/dev/null || true); do
    [[ -r "/proc/$p/cmdline" ]] || continue
    cwd="$(readlink "/proc/$p/cwd" 2>/dev/null || true)"
    while IFS= read -r -d '' a; do
      if [[ "$a" == "$COMFY_DIR/main.py" ]] || { [[ "$cwd" == "$COMFY_DIR" ]] && [[ "$a" == "main.py" || "$a" == "./main.py" ]]; }; then
        echo "$p"; return 0
      fi
    done < "/proc/$p/cmdline"
  done
  return 0
}

restart_comfy() {
  local pid="" args=() port=8188 q i
  pid="$(comfy_pid)"
  if [[ -z "$pid" ]]; then
    warn "Khong thay ComfyUI dang chay trong $COMFY_DIR - tu chay lai: cd $COMFY_DIR && $PY main.py --listen"
    return 0
  fi
  mapfile -d '' args < "/proc/$pid/cmdline"
  for ((i = 0; i < ${#args[@]}; i++)); do
    if [[ "${args[$i]}" == "--port" ]]; then port="${args[$((i + 1))]:-8188}"; fi
  done
  if command -v curl >/dev/null 2>&1; then
    q="$(curl -s --max-time 5 "http://127.0.0.1:$port/queue" 2>/dev/null || true)"
    if [[ -n "$q" && "$q" != *'"queue_running": []'* && "$q" != *'"queue_running":[]'* ]]; then
      warn "ComfyUI dang co job chay - KHONG tu restart. Khi xong hay khoi dong lai ComfyUI thu cong"
      return 0
    fi
  fi
  log "Tat ComfyUI (pid $pid)"
  kill "$pid" 2>/dev/null || true
  for ((i = 0; i < 30; i++)); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
  if kill -0 "$pid" 2>/dev/null; then kill -9 "$pid" 2>/dev/null || true; sleep 1; fi
  sleep 3
  # Neu supervisor/docker da tu bat lai thi khong bat them (tranh trung port)
  if [[ -n "$(comfy_pid)" ]]; then
    ok "ComfyUI da duoc tu khoi dong lai (supervisor)"
    return 0
  fi
  log "Chay lai ComfyUI: ${args[*]}  (log: $COMFY_DIR/comfyui-restart.log)"
  ( cd "$COMFY_DIR" || exit 1; exec setsid nohup "${args[@]}" ) > "$COMFY_DIR/comfyui-restart.log" 2>&1 < /dev/null &
  disown 2>/dev/null || true
  sleep 2
  ok "Da khoi dong lai ComfyUI - doi vai chuc giay roi Ctrl+Shift+R tren trinh duyet"
}

# ---------- tong ket ----------

if [[ "$DRY_RUN" == "1" ]]; then
  echo; warn "DRY_RUN - chua tai gi. Bo bien nay de tai that."
  exit 0
fi

echo
ok "Hoan tat ($TOTAL file moi tai)"
CV="$(grep -oE '__version__ = "[^"]+"' "$COMFY_DIR/comfyui_version.py" 2>/dev/null | cut -d'"' -f2 || true)"
if [[ -n "$CV" ]]; then
  if [[ "$(printf '%s\n0.37.0\n' "$CV" | sort -V | head -1)" == "0.37.0" ]]; then
    ok "ComfyUI tren dia: $CV (>= 0.37.0)"
  else
    warn "ComfyUI tren dia: $CV < 0.37.0 - workflow can >= 0.37.0 (buoc cap nhat that bai? xem log o tren)"
  fi
fi
echo
du -shL "$M/diffusion_models/minimax_h3_ref2va_pruned_int8_convrot.safetensors" \
        "$M/text_encoders/qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors" \
        "$M"/vae/minimax_h3_*_vae_*.safetensors "$M"/loras/minimax_h3_{turbo,flf2v}*.safetensors \
        "$M/upscale_models/RealESRGAN_x2.pth" "$M"/model_patches/minimax_h3_fun_controlnet*.safetensors 2>/dev/null || true

if [[ "$RESTART" == "1" ]]; then
  echo
  restart_comfy
fi

cat <<EOT

Buoc tiep theo:
  1. Khoi dong lai ComfyUI (bo qua neu da dung RESTART=1) - UI van bao ban cu cho den khi restart
  2. Tren trinh duyet bam Ctrl+Shift+R
  3. Workflow > Browse > MickmumpitzH3 > chon H3-IMAGE / H3-VIDEO / H3-VOICE / H3-UPSCALE / H3-UPSCALE-RTX4K
  4. Node Load CLIP phai de type = minimax
  5. Neu node con do: Manager > Install Missing Custom Nodes > khoi dong lai
EOT
