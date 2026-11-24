#!/bin/sh

# Load the project-local CLI tools and the project-local Codex skill.
PROJECT_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
export PATH="$PROJECT_ROOT/.tools/bin:$PATH"
export IPSW_SKILL_DIR="$PROJECT_ROOT/.agents/skills/ipsw"
export UNFAIRPLAY_MODEL_DIR="$PROJECT_ROOT/.tools/data/unfairplay-model"

echo "项目工具已加入 PATH: $PROJECT_ROOT/.tools/bin"
echo "可用命令: ipsw, ipatool, unfairplay"
echo "UnfairPlay 模型目录: $UNFAIRPLAY_MODEL_DIR"
