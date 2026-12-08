# h3 - MiniMax H3 (Ep41) cho ComfyUI

Cai model cua 2 workflow **02. Character Swap LoRA** va **04. Head Swap LoRA**, kem du bo 27 workflow + anh/video mau Ep41, bang 1 lenh:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/qj365/h3/main/install-minimax-h3.sh)
```

Script cai:

| Thanh phan | Dich |
|---|---|
| ComfyUI-Pixaroma (+ ffmpeg) | `custom_nodes/` |
| `minimax_h3_ref2va_pruned_int8_convrot` (19.5 GB) | `models/diffusion_models/h3/` |
| `qwen3vl_32b_minimax_h3_nvfp4_awq` (text encoder) | `models/text_encoders/` |
| `minimax_h3_video_vae_int8_convrot`, `minimax_h3_audio_vae_fp32` | `models/vae/` |
| LoRA DMAD 4step, character swap, head swap | `models/loras/h3/` |
| 27 workflow Ep41 (file da co thi giu nguyen, `FORCE=1` de ghi de) | `user/default/workflows/` |
| 37 anh/video/audio mau Ep41 | `input/` |

Script chay song song: cap nhat ComfyUI + cai Pixaroma + chep workflow chay nen trong luc tai model (toi da `JOBS=3` file cung luc), cap nhat ComfyUI len ban moi nhat, kiem tra sha256 sau khi tai va tu tai lai file hong.
Tuy chon (`JOBS=3`, `CONN=16`, `UPDATE_COMFY=0`, `WITH_PIXAROMA=0`, `FORCE=1`, `VERIFY=0`, `DRY_RUN=1`, `COMFY_DIR=...`) nam o dau file script.

```bash
DRY_RUN=1 COMFY_DIR=/workspace/ComfyUI bash <(curl -fsSL https://raw.githubusercontent.com/qj365/h3/main/install-minimax-h3.sh)
```

Chi model cua workflow 02 va 04 duoc tai; cac workflow khac can them model rieng.

---

## v2 – Mickmumpitz "Make your own AI" (6 workflow H3)

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/qj365/h3/main/install-mickmumpitz-h3.sh)
```

Workflow: `H3-IMAGE`, `H3-VIDEO`, `H3-VOICE`, `H3-UPSCALE`, `H3-UPSCALE-RTX4K`; thêm `H3-TURNAROUND` nếu `WITH_TURNAROUND=1` (thư mục `anime/`, cài vào `user/default/workflows/MickmumpitzH3`).

| Thành phần | File | Thư mục |
|---|---|---|
| Diffusion | `minimax_h3_ref2va_pruned_int8_convrot` | `models/diffusion_models` |
| Text encoder | `qwen3vl_32b_minimax_h3_nvfp4_awq` | `models/text_encoders` |
| VAE | `minimax_h3_video_vae_fp16` + `minimax_h3_audio_vae_fp32` | `models/vae` |
| LoRA | `minimax_h3_turbo_v4_step600_ema_pruned_comfyui`, `minimax_h3_flf2v_lora_v1` (Orbit, chỉ khi `WITH_TURNAROUND=1`) | `models/loras` |
| Upscale | `RealESRGAN_x2.pth` | `models/upscale_models` |
| Model patch | `minimax_h3_fun_controlnet_union_2.0_pruned_int8_convrot` (VIDEO REFERENCE) | `models/model_patches` |
| Custom node | KJNodes, Mickmumpitz Nodes, rgthree-comfy, MMH3 Ultimate Upscale, NVIDIA RTX nodes (+ `nvidia-vfx`) | `custom_nodes` |

Tùy chọn: `RESTART=1` (tự khởi động lại ComfyUI sau khi cài; bỏ qua nếu đang có job chạy), `WITH_TURNAROUND=1` (cài thêm TURNAROUND, mặc định tắt), `WITH_RTX=0` (bỏ node RTX 4K), `WITH_CONTROLNET=0` (bỏ controlnet 4.5 GB), cùng các biến `JOBS`, `CONN`, `UPDATE_COMFY`, `FORCE`, `VERIFY`, `DRY_RUN`, `COMFY_DIR` như v1.
File model trùng tên đã tải ở `h3/` bởi v1 được dùng lại bằng hard link (không tải lại, không tốn thêm dung lượng).
