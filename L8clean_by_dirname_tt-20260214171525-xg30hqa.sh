#!/bin/bash

# ================= 1. 路径配置 =================
# 格式："/你的/路径"
TARGET_DIRS=(
    "/data/L1/L1-AOI-1/Mapdata"
    "/data/L2/L1-AOI-1/Mapdata"
)

# ================= 2. 参数配置 =================
DAYS_AGO=60
TIMEOUT_SEC=30
LIST_FILE="/tmp/folders_to_delete.list"
EMPTY_DIR="/tmp/rsync_empty_dir_strict"

# ================= 3. 核心修复区 (日期计算) =================

# 尝试计算截止日期 (兼容模式)
# 逻辑：获取当前秒数 -> 减去60天的秒数 -> 转回 YYYYMMDD 格式
if date -d "-$DAYS_AGO days" +%Y%m%d >/dev/null 2>&1; then
    # 方案A: 适用于标准 Linux (Ubuntu/CentOS/群晖)
    DEADLINE_DATE=$(date -d "-$DAYS_AGO days" +%Y%m%d)
else
    # 方案B: 适用于 Docker/Alpine/Busybox (您的环境)
    CURRENT_SEC=$(date +%s)
    DIFF_SEC=$((DAYS_AGO * 86400))
    TARGET_SEC=$((CURRENT_SEC - DIFF_SEC))
    # 某些精简版 date 需要 @前缀，某些不需要，这里尝试最通用的 @
    DEADLINE_DATE=$(date -d "@$TARGET_SEC" +%Y%m%d 2>/dev/null)
    
    # 如果方案B也失败(极罕见)，尝试方案C(不带@)
    if [ -z "$DEADLINE_DATE" ]; then
        DEADLINE_DATE=$(date -d "$TARGET_SEC" +%Y%m%d)
    fi
fi

# 🚨 安全检查：如果算不出日期，立即停止！防止误判
if [ -z "$DEADLINE_DATE" ] || [ ${#DEADLINE_DATE} -ne 8 ]; then
    echo "❌ 严重错误：无法计算截止日期。"
    echo "   当前环境的 date 命令不支持常用的计算方式。"
    exit 1
fi

# ===============================================

> "$LIST_FILE"
mkdir -p "$EMPTY_DIR"

echo "========================================"
echo "👁️  启动可视化扫描 (严格8位模式)"
echo "📅 截止日期: $DEADLINE_DATE (小于此日期的将删除)"
echo "========================================"

# 统计扫描到的总数量
TOTAL_SCANNED=0

for SEARCH_ROOT in "${TARGET_DIRS[@]}"; do
    echo ""
    echo "📂 正在进入目录: $SEARCH_ROOT"
    
    if [ ! -d "$SEARCH_ROOT" ]; then
        echo "   ❌ [跳过] 路径不存在"
        continue
    fi

    # [核心逻辑]
    # 使用 process substitution < <(...) 解决 while 循环变量丢失问题
    while read FOLDER_PATH; do
        FOLDER_NAME=$(basename "$FOLDER_PATH")
        TOTAL_SCANNED=$((TOTAL_SCANNED+1))
        
        # 再次确保 FOLDER_NAME 是数字，防止报错
        if ! [[ "$FOLDER_NAME" =~ ^[0-9]+$ ]]; then
            continue
        fi

        # 日期比对 (字符串比较即可，无需 -lt 整数比较，更兼容)
        if [[ "$FOLDER_NAME" < "$DEADLINE_DATE" ]]; then
            # 过期 -> 红色或显眼提示
            echo "   🗑️  [过期-待删] $FOLDER_NAME"
            echo "$FOLDER_PATH" >> "$LIST_FILE"
        else
            # 未过期 -> 绿色或普通提示
            echo "   🛡️  [安全-保留] $FOLDER_NAME"
        fi
    done < <(find "$SEARCH_ROOT" -maxdepth 3 -type d -name "[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]" | sort)
done

echo "========================================"
echo "📊 扫描结束。"

# --- 结果处理 ---

if [ ! -s "$LIST_FILE" ]; then
    echo "✅ 结果: 在扫描到的 $TOTAL_SCANNED 个文件夹中，没有发现过期数据。"
    rm -rf "$LIST_FILE" "$EMPTY_DIR"
    exit 0
fi

COUNT=$(wc -l < "$LIST_FILE")
echo "🚨 警告: 发现 $COUNT 个文件夹准备删除！清单如下："
echo "----------------------------------------"
cat "$LIST_FILE"
echo "----------------------------------------"

# 倒计时确认
echo ""
echo "⏳ 请确认以上列表 (30秒倒计时)"
echo "   [输入 yes] -> 立即删除"
echo "   [不输入]   -> 30秒后自动执行删除"
echo ""

read -t $TIMEOUT_SEC -p "请输入 (yes/no): " USER_INPUT
EXIT_CODE=$?
EXECUTE_DELETE="false"

if [ $EXIT_CODE -gt 128 ]; then
    echo -e "\n⏰ 倒计时结束，执行自动删除..."
    EXECUTE_DELETE="true"
elif [[ "$USER_INPUT" == "yes" || "$USER_INPUT" == "y" ]]; then
    echo -e "\n👌 确认执行..."
    EXECUTE_DELETE="true"
else
    echo -e "\n🛑 已手动取消。"
    rm -rf "$LIST_FILE" "$EMPTY_DIR"
    exit 0
fi

if [ "$EXECUTE_DELETE" == "true" ]; then
    echo "🚀 开始清理..."
    # 检查 rsync 是否存在
    if ! command -v rsync &> /dev/null; then
        echo "❌ 错误: 未找到 rsync 命令，无法执行快速删除。请先安装 rsync。"
        exit 1
    fi

    while read TARGET_FOLDER; do
        if [ -d "$TARGET_FOLDER" ]; then
            echo "   🔥 [删除中] $TARGET_FOLDER"
            rsync -a --delete --force "$EMPTY_DIR/" "$TARGET_FOLDER/"
            rm -rf "$TARGET_FOLDER"
        fi
    done < "$LIST_FILE"
    echo "🎉 所有清理完成！"
fi

rm -rf "$LIST_FILE" "$EMPTY_DIR"