#!/bin/bash

# Deployment script for Qwen-Image-2512-Turbo-LoRA-Demo
# Target System: Linux
# Usage: ./deploy.sh

set -euo pipefail

# Configuration
PORT=${PORT:-18004}
VENV_DIR=${VENV_DIR:-"venv"}
MODEL_DIR=${MODEL_DIR:-"models"}

echo "=================================================="
echo "   Qwen-Image-2512-Turbo-LoRA-Demo Deployment"
echo "=================================================="

# --- 0. System Checks ---
echo "[0/6] Checking system requirements..."

# Check for Git
if ! command -v git &> /dev/null; then
    echo "❌ Error: git is not installed."
    echo "   Please install git first (e.g., 'sudo apt-get install git' or 'sudo yum install git')"
    exit 1
fi

# Check for Python 3
if ! command -v python3 &> /dev/null; then
    echo "❌ Error: python3 could not be found."
    echo "   Please install Python 3.10+ (e.g., 'sudo apt-get install python3')"
    exit 1
fi

# Check for NVIDIA GPU (Optional but recommended)
if command -v nvidia-smi &> /dev/null; then
    echo "✓ NVIDIA GPU detected:"
    nvidia-smi --query-gpu=name,memory.total --format=csv,noheader
else
    echo "⚠️  WARNING: No NVIDIA GPU detected (nvidia-smi not found)."
    echo "   This application requires a GPU for reasonable performance."
    echo "   If you are on a CPU-only server, generation will be extremely slow."
    read -p "   Continue anyway? (y/n) " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        exit 1
    fi
fi

# --- 1. Environment Setup ---
echo "[1/6] Setting up virtual environment..."
if [ ! -d "$VENV_DIR" ]; then
    python3 -m venv $VENV_DIR
    echo "✓ Virtual environment created in $VENV_DIR"
else
    echo "✓ Virtual environment already exists."
fi

# Activate virtual environment
source $VENV_DIR/bin/activate

python3 -m pip install --upgrade pip > /dev/null 2>&1

export PIP_DISABLE_PIP_VERSION_CHECK=1
export PIP_NO_INPUT=1

if [ -d "cutlass" ] && [ -f "cutlass/__init__.py" ]; then
    echo "⚠️  Detected local ./cutlass package directory which will shadow real CUTLASS DSL modules."
    echo "   Removing ./cutlass ..."
    rm -rf "cutlass"
fi

echo "[1/6] Checking venv permissions..."
python3 - <<'PY'
import os
import site
import sys

paths = []
try:
    paths = site.getsitepackages() or []
except Exception:
    pass

if not paths:
    try:
        import sysconfig
        p = sysconfig.get_paths().get("purelib")
        if p:
            paths = [p]
    except Exception:
        paths = []

if not paths:
    print("⚠️  Could not determine site-packages path for permission check.")
    sys.exit(0)

target = paths[0]
test_path = os.path.join(target, ".write_test_diffsynth")
try:
    with open(test_path, "w") as f:
        f.write("ok")
    os.remove(test_path)
except OSError as e:
    print(f"❌ Venv site-packages is not writable: {target}")
    print(f"   OSError: {e}")
    print("   Fix options (choose one):")
    print("   1) Fix ownership: sudo chown -R $(id -u):$(id -g) venv")
    print("   2) Recreate venv: rm -rf venv && python3 -m venv venv")
    sys.exit(1)

print("✓ Venv site-packages is writable.")
PY

# --- 2. DiffSynth-Engine Setup ---
echo "[2/6] Checking DiffSynth-Engine..."
DIFFSYNTH_DIR="DiffSynth-Engine"
DIFFSYNTH_REPO="https://github.com/modelscope/DiffSynth-Engine.git"
UPDATE_DIFFSYNTH_ENGINE=${UPDATE_DIFFSYNTH_ENGINE:-0}

if [ ! -d "$DIFFSYNTH_DIR" ]; then
    echo "📥 Cloning DiffSynth-Engine..."
    git clone $DIFFSYNTH_REPO
else
    # Check if we can update (only if .git exists)
    if [ -d "$DIFFSYNTH_DIR/.git" ]; then
        echo "✓ DiffSynth-Engine directory exists."
        if [ "$UPDATE_DIFFSYNTH_ENGINE" = "1" ]; then
            echo "🔄 Updating DiffSynth-Engine..."
            cd $DIFFSYNTH_DIR && git pull && cd ..
        fi
    else
        echo "✓ DiffSynth-Engine directory exists (no git)."
    fi
fi

echo "[3/6] Checking dependencies..."

PIP_FLAGS="--prefer-binary"
INDEX_URL=${INDEX_URL:-"https://pypi.org/simple"}
CUDA_WHL=${CUDA_WHL:-"cu121"}
TORCH_VERSION=${TORCH_VERSION:-"2.8.0"}
FLASH_ATTN_VERSION=${FLASH_ATTN_VERSION:-"2.8.3"}
FLASH_ATTN_COMMUNITY_TAG=${FLASH_ATTN_COMMUNITY_TAG:-"v0.7.0"}
FORCE_TORCH_INSTALL=${FORCE_TORCH_INSTALL:-0}
CUTLASS_DSL_VERSION=${CUTLASS_DSL_VERSION:-"4.2.1"}
FORCE_FLASH_ATTN_INSTALL=${FORCE_FLASH_ATTN_INSTALL:-0}

pip install $PIP_FLAGS --index-url "${INDEX_URL}" ninja packaging wheel setuptools > /dev/null 2>&1

export PIP_INDEX_URL="${INDEX_URL}"

echo "📦 Checking torch..."
if [ "$FORCE_TORCH_INSTALL" = "1" ]; then
    echo "📦 FORCE_TORCH_INSTALL=1: reinstalling torch (${TORCH_VERSION}+${CUDA_WHL})..."
    pip install $PIP_FLAGS --index-url "${INDEX_URL}" --upgrade --force-reinstall "torch==${TORCH_VERSION}+${CUDA_WHL}" --extra-index-url "https://download.pytorch.org/whl/${CUDA_WHL}"
elif python3 -c "import torch; print(torch.__version__)" &> /dev/null; then
    echo "✓ torch is already installed."
    DETECTED_CUDA=$(python3 -c "import torch; print(torch.version.cuda or '')")
    if [ -n "${DETECTED_CUDA}" ]; then
        if [[ "${DETECTED_CUDA}" == 12.* ]]; then
            CUDA_WHL="cu12${DETECTED_CUDA#12.}"
        elif [[ "${DETECTED_CUDA}" == 11.* ]]; then
            CUDA_WHL="cu11${DETECTED_CUDA#11.}"
        fi
    fi
else
    echo "📦 Installing torch (${TORCH_VERSION}+${CUDA_WHL})..."
    pip install $PIP_FLAGS --index-url "${INDEX_URL}" "torch==${TORCH_VERSION}+${CUDA_WHL}" --extra-index-url "https://download.pytorch.org/whl/${CUDA_WHL}"
fi

echo "📦 Checking flash-attn..."
if [ "$FORCE_FLASH_ATTN_INSTALL" = "1" ]; then
    pip uninstall -y flash-attn > /dev/null 2>&1 || true
fi

if python3 -c "import flash_attn" &> /dev/null; then
    echo "✓ flash-attn is already installed. Skipping installation."
else
    export FLASH_ATTENTION_SKIP_CUDA_BUILD=TRUE

    if [ -n "${FLASH_ATTN_WHEEL_URL:-}" ]; then
        pip install "${FLASH_ATTN_WHEEL_URL}" --no-deps
    else
        PY_TAG=$(python3 -c "import sys; print(f'cp{sys.version_info.major}{sys.version_info.minor}')")
        TORCH_MM=$(python3 -c "import torch; v=torch.__version__.split('+')[0]; print('.'.join(v.split('.')[:2]))")
        CUDA_TAG=$(python3 -c "import torch; c=torch.version.cuda or ''; print('cu12' if c.startswith('12') else ('cu11' if c.startswith('11') else ''))")
        CXX11ABI=$(python3 -c "import torch; print('TRUE' if torch._C._GLIBCXX_USE_CXX11_ABI else 'FALSE')")

        if [ -z "${CUDA_TAG}" ]; then
            echo "❌ Cannot determine CUDA version from PyTorch."
            echo "   Set FLASH_ATTN_WHEEL_URL manually to a matching wheel."
            exit 1
        fi

        WHEEL="flash_attn-${FLASH_ATTN_VERSION}+${CUDA_TAG}torch${TORCH_MM}cxx11abi${CXX11ABI}-${PY_TAG}-${PY_TAG}-linux_x86_64.whl"
        URL="https://github.com/Dao-AILab/flash-attention/releases/download/v${FLASH_ATTN_VERSION}/${WHEEL}"
        echo "📦 Installing flash-attn wheel: ${WHEEL}"
        if pip install "$URL" --no-deps; then
            echo "✓ flash-attn installed from official release."
        else
            echo "⚠️  Official flash-attn wheel not found for this torch/cuda combo."
            echo "   Trying community prebuilt wheels..."

            CUDA_FULL=$(python3 -c "import torch; c=torch.version.cuda or ''; print('cu' + c.replace('.', '') if c else '')")
            if [ -z "${CUDA_FULL}" ]; then
                echo "❌ Cannot determine full CUDA tag (e.g. cu128) from PyTorch."
                echo "   Set FLASH_ATTN_WHEEL_URL manually to a matching wheel."
                exit 1
            fi

            WHEEL2="flash_attn-${FLASH_ATTN_VERSION}+${CUDA_FULL}torch${TORCH_MM}-${PY_TAG}-${PY_TAG}-linux_x86_64.whl"
            URL2="https://github.com/mjun0812/flash-attention-prebuild-wheels/releases/download/${FLASH_ATTN_COMMUNITY_TAG}/${WHEEL2}"
            echo "📦 Installing flash-attn community wheel: ${WHEEL2}"
            if pip install "$URL2" --no-deps; then
                echo "✓ flash-attn installed from community wheels (${FLASH_ATTN_COMMUNITY_TAG})."
            else
                echo "❌ No prebuilt flash-attn wheel found."
                echo "   Fix options:"
                echo "   - Set FLASH_ATTN_WHEEL_URL to a working wheel URL"
                echo "   - Or install a supported torch version (e.g. TORCH_VERSION=2.4.1 CUDA_WHL=cu121)"
                exit 1
            fi
        fi
    fi
fi

echo "📦 Checking remaining Python packages..."
pip install $PIP_FLAGS --index-url "${INDEX_URL}" -r requirements.txt --extra-index-url "https://download.pytorch.org/whl/${CUDA_WHL}"

# Install DiffSynth-Engine in editable mode (safe to re-run)
echo "📦 Installing DiffSynth-Engine..."
export SETUPTOOLS_SCM_PRETEND_VERSION="0.6.0"
DIFFSYNTH_ENGINE_PYPI_VERSION=${DIFFSYNTH_ENGINE_PYPI_VERSION:-"0.6.0"}
USE_PYPI_DIFFSYNTH_ENGINE_FALLBACK=${USE_PYPI_DIFFSYNTH_ENGINE_FALLBACK:-1}

if [ -d "${DIFFSYNTH_DIR}/diffsynth_engine.egg-info" ]; then
    rm -rf "${DIFFSYNTH_DIR}/diffsynth_engine.egg-info" 2>/dev/null || true
fi

if [ -d "${DIFFSYNTH_DIR}/diffsynth_engine.egg-info" ]; then
    echo "⚠️  Cannot remove ${DIFFSYNTH_DIR}/diffsynth_engine.egg-info (permission issue)."
    echo "   Suggested fix (one-time):"
    echo "   - sudo chown -R $(id -u):$(id -g) ${DIFFSYNTH_DIR}"
    echo "   - rm -rf ${DIFFSYNTH_DIR}/diffsynth_engine.egg-info"

    if [ "$USE_PYPI_DIFFSYNTH_ENGINE_FALLBACK" = "1" ]; then
        echo "📦 Falling back to PyPI package diffsynth-engine==${DIFFSYNTH_ENGINE_PYPI_VERSION}..."
        pip install $PIP_FLAGS --index-url "${INDEX_URL}" "diffsynth-engine==${DIFFSYNTH_ENGINE_PYPI_VERSION}"
    else
        exit 1
    fi
else
    pip install -e $DIFFSYNTH_DIR
fi

echo "📦 Resolving diffsynth_engine runtime deps..."
for _i in 1 2 3 4 5; do
    set +e
    PY_OUT=$(python3 - <<'PY'
import sys

try:
    import torch  # noqa: F401
    import diffsynth_engine  # noqa: F401
except ModuleNotFoundError as e:
    print(e.name or '')
    sys.exit(2)
except ImportError as e:
    msg = str(e)
    if "No module named" in msg:
        try:
            name = msg.split("No module named", 1)[1].strip().strip(":").strip().strip("\"").strip("'")
        except Exception:
            name = ''
        print(name)
        sys.exit(2)
    raise

print('')
sys.exit(0)
PY
    2>&1)
    PY_STATUS=$?
    set -e

    if [ "$PY_STATUS" = "0" ]; then
        break
    fi

    if [ "$PY_STATUS" != "2" ]; then
        echo "❌ diffsynth_engine import failed during dependency resolution."
        echo "$PY_OUT"
        exit 1
    fi

    MISSING_MODULE=$(echo "$PY_OUT" | tail -n 1)
    if [ -z "$MISSING_MODULE" ]; then
        echo "❌ diffsynth_engine import failed, but missing module name is empty."
        echo "$PY_OUT"
        exit 1
    fi

    echo "📦 Missing module detected: ${MISSING_MODULE}"
    case "$MISSING_MODULE" in
        cuda)
            pip install $PIP_FLAGS --index-url "${INDEX_URL}" cuda-python
            ;;
        cutlass|cutlass.utils.ampere_helpers|cutlass.utils.ampere_helpers*)
            pip uninstall -y nvidia-cutlass-dsl > /dev/null 2>&1 || true
            pip install $PIP_FLAGS --index-url "${INDEX_URL}" "nvidia-cutlass-dsl==${CUTLASS_DSL_VERSION}"
            ;;
        torch.distributed.tensor.parallel._utils|torch.distributed.tensor.parallel*)
            TARGET_TORCH_VERSION_FOR_DIFFSYNTH=${TARGET_TORCH_VERSION_FOR_DIFFSYNTH:-"2.8.0"}
            echo "📦 Installing compatible torch for diffsynth_engine: ${TARGET_TORCH_VERSION_FOR_DIFFSYNTH}+${CUDA_WHL}"
            pip install $PIP_FLAGS --index-url "${INDEX_URL}" --upgrade --force-reinstall "torch==${TARGET_TORCH_VERSION_FOR_DIFFSYNTH}+${CUDA_WHL}" --extra-index-url "https://download.pytorch.org/whl/${CUDA_WHL}"
            echo "📦 Installing compatible torchvision==0.23.0"
            pip install $PIP_FLAGS --index-url "${INDEX_URL}" --upgrade --force-reinstall "torchvision==0.23.0"
            FORCE_FLASH_ATTN_INSTALL=1
            ;;
        transformers)
            pip install $PIP_FLAGS --index-url "${INDEX_URL}" transformers
            ;;
        *)
            echo "❌ Missing Python module: ${MISSING_MODULE}"
            echo "   Please add it to requirements.txt or install it manually, then rerun deploy.sh"
            exit 1
            ;;
    esac
done

echo "📦 Ensuring required GPU runtime modules..."
for _mod in cuda cutlass; do
    if [ "$_mod" = "cuda" ]; then
        if python3 -c "from cuda import cudart" &> /dev/null; then
            echo "✓ cuda-python is available."
        else
            echo "📦 Installing cuda-python..."
            pip install $PIP_FLAGS --index-url "${INDEX_URL}" cuda-python

            if ! python3 -c "from cuda import cudart" &> /dev/null; then
                echo "⚠️  cuda-python import check failed. Attempting to repair CUDA Python bindings..."
                pip uninstall -y cuda cuda-python cuda-bindings cuda-pathfinder > /dev/null 2>&1 || true
                pip install $PIP_FLAGS --index-url "${INDEX_URL}" cuda-python
            fi
        fi
    fi

    if [ "$_mod" = "cutlass" ]; then
        if python3 -c "import cutlass.cute; import cutlass.utils.ampere_helpers" &> /dev/null; then
            echo "✓ cutlass.cute + cutlass.utils.ampere_helpers are available."
        else
            echo "⚠️  CUTLASS DSL check failed. Attempting to repair CUTLASS DSL install..."

            set +e
            python3 - <<'PY'
try:
    import cutlass
    print(f"   cutlass import path: {getattr(cutlass, '__file__', 'n/a')}")
except Exception as e:
    print(f"   cutlass import failed: {e}")
PY
            set -e

            pip uninstall -y nvidia-cutlass nvidia-cutlass-dsl cutlass > /dev/null 2>&1 || true
            pip install $PIP_FLAGS --index-url "${INDEX_URL}" --upgrade --force-reinstall "nvidia-cutlass-dsl==${CUTLASS_DSL_VERSION}"

            if python3 -c "import cutlass.cute; import cutlass.utils.ampere_helpers" &> /dev/null; then
                echo "✓ cutlass.cute + cutlass.utils.ampere_helpers are available."
            else
                echo "❌ CUTLASS DSL still cannot be imported (need cutlass.cute + cutlass.utils.ampere_helpers)."
                python3 - <<'PY'
import pkgutil
import importlib.metadata

import cutlass
print(f"cutlass import path: {getattr(cutlass, '__file__', 'n/a')}")
try:
    print(f"nvidia-cutlass-dsl version: {importlib.metadata.version('nvidia-cutlass-dsl')}")
except Exception as e:
    print(f"nvidia-cutlass-dsl version: unknown ({e})")
mods = []
try:
    for m in pkgutil.iter_modules(getattr(cutlass, '__path__', [])):
        mods.append(m.name)
except Exception:
    pass
print(f"cutlass submodules (first 30): {mods[:30]}")
PY
                echo "   Fix options:"
                echo "   - Ensure you are using the venv's python/pip (activate venv)"
                echo "   - Set INDEX_URL to a working mirror and rerun"
                exit 1
            fi
        fi
    fi
done

echo "📦 Ensuring flash-attn matches torch..."
set +e
python3 -c "import torch, flash_attn; print(torch.__version__)" > /dev/null 2>&1
FLASH_ATTN_OK=$?
set -e

if [ "$FORCE_FLASH_ATTN_INSTALL" = "1" ] || [ "$FLASH_ATTN_OK" != "0" ]; then
    pip uninstall -y flash-attn > /dev/null 2>&1 || true

    export FLASH_ATTENTION_SKIP_CUDA_BUILD=TRUE

    if [ -n "${FLASH_ATTN_WHEEL_URL:-}" ]; then
        pip install "${FLASH_ATTN_WHEEL_URL}" --no-deps
    else
        PY_TAG=$(python3 -c "import sys; print(f'cp{sys.version_info.major}{sys.version_info.minor}')")
        TORCH_MM=$(python3 -c "import torch; v=torch.__version__.split('+')[0]; print('.'.join(v.split('.')[:2]))")
        CUDA_TAG=$(python3 -c "import torch; c=torch.version.cuda or ''; print('cu12' if c.startswith('12') else ('cu11' if c.startswith('11') else ''))")
        CXX11ABI=$(python3 -c "import torch; print('TRUE' if torch._C._GLIBCXX_USE_CXX11_ABI else 'FALSE')")

        if [ -z "${CUDA_TAG}" ]; then
            echo "❌ Cannot determine CUDA version from PyTorch for flash-attn wheel selection."
            echo "   Set FLASH_ATTN_WHEEL_URL manually to a matching wheel."
            exit 1
        fi

        WHEEL="flash_attn-${FLASH_ATTN_VERSION}+${CUDA_TAG}torch${TORCH_MM}cxx11abi${CXX11ABI}-${PY_TAG}-${PY_TAG}-linux_x86_64.whl"
        URL="https://github.com/Dao-AILab/flash-attention/releases/download/v${FLASH_ATTN_VERSION}/${WHEEL}"
        echo "📦 Installing flash-attn wheel: ${WHEEL}"

        if pip install "$URL" --no-deps; then
            echo "✓ flash-attn installed from official release."
        else
            CUDA_FULL=$(python3 -c "import torch; c=torch.version.cuda or ''; print('cu' + c.replace('.', '') if c else '')")
            if [ -z "${CUDA_FULL}" ]; then
                echo "❌ Cannot determine full CUDA tag (e.g. cu128) from PyTorch."
                echo "   Set FLASH_ATTN_WHEEL_URL manually to a matching wheel."
                exit 1
            fi

            WHEEL2="flash_attn-${FLASH_ATTN_VERSION}+${CUDA_FULL}torch${TORCH_MM}-${PY_TAG}-${PY_TAG}-linux_x86_64.whl"
            URL2="https://github.com/mjun0812/flash-attention-prebuild-wheels/releases/download/${FLASH_ATTN_COMMUNITY_TAG}/${WHEEL2}"
            echo "📦 Installing flash-attn community wheel: ${WHEEL2}"
            if pip install "$URL2" --no-deps; then
                echo "✓ flash-attn installed from community wheels (${FLASH_ATTN_COMMUNITY_TAG})."
            else
                echo "❌ No prebuilt flash-attn wheel found for this torch/cuda combo."
                echo "   Fix options:"
                echo "   - Set FLASH_ATTN_WHEEL_URL to a working wheel URL"
                echo "   - Or change TORCH_VERSION/CUDA_WHL to a supported combo"
                exit 1
            fi
        fi
    fi
fi

# --- 4. Verification ---
echo "[4/6] Verifying installation..."
python3 -c "
import sys
try:
    print('   Checking torch...', end=' ')
    import torch
    print(f'OK ({torch.__version__}, CUDA: {torch.cuda.is_available()})')
    
    print('   Checking diffsynth_engine...', end=' ')
    import diffsynth_engine
    print(f'OK ({diffsynth_engine.__file__})')
    
    print('   Checking gradio...', end=' ')
    import gradio
    print(f'OK ({gradio.__version__})')

    print('   Checking transformers...', end=' ')
    import transformers
    print(f'OK ({transformers.__version__})')

    print('   Checking flash_attn...', end=' ')
    import flash_attn
    print('OK')

    print('   Checking cuda-python...', end=' ')
    try:
        from cuda import cudart
    except Exception:
        try:
            from cuda.bindings import cudart
        except Exception as e:
            print(f'WARN ({e})')
        else:
            print('OK')
    else:
        print('OK')

    print('   Checking cutlass.cute + ampere_helpers...', end=' ')
    import cutlass.cute
    import cutlass.utils.ampere_helpers
    print('OK')
    
except ImportError as e:
    print(f'\n❌ Import Error: {e}')
    print('   Please check the installation logs above.')
    sys.exit(1)
except Exception as e:
    print(f'\n❌ Unexpected Error: {e}')
    sys.exit(1)
"

# --- 5. Environment Configuration ---
echo "[5/6] Configuring environment..."
export MODEL_DIR=$(pwd)/$MODEL_DIR
export SERVER_PORT=$PORT
export GRADIO_SERVER_NAME="0.0.0.0"
export TMPDIR="$(pwd)/.tmp"
mkdir -p "$TMPDIR" "$TMPDIR/gradio" "$TMPDIR/gradio_cache"
export GRADIO_TEMP_DIR="$TMPDIR/gradio"
export GRADIO_CACHE_DIR="$TMPDIR/gradio_cache"
export PYTORCH_CUDA_ALLOC_CONF=${PYTORCH_CUDA_ALLOC_CONF:-"expandable_segments:True"}
export GRADIO_CONCURRENCY=${GRADIO_CONCURRENCY:-"1"}
export OFFLOAD_MODE=${OFFLOAD_MODE:-"sequential_cpu_offload"}
export DEVICE=${DEVICE:-"cuda"}
export AUTO_UNLOAD_OTHER_MODEL=${AUTO_UNLOAD_OTHER_MODEL:-"1"}
export PYTHONPATH="$(pwd)${PYTHONPATH:+:$PYTHONPATH}"

# Create model directory
mkdir -p $MODEL_DIR

# --- 6. Launch ---
echo "[6/6] Launching application..."
echo "=================================================="
echo "🚀 Server starting on port $PORT"
echo "📂 Models directory: $MODEL_DIR"
echo "   (Models will be downloaded automatically on first run)"
echo "=================================================="

exec python app.py
