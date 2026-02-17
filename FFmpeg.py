import os
import subprocess
import json
import math

def get_video_info(input_file):
    """获取视频时长和字节大小"""
    cmd = [
        'ffprobe', '-v', 'quiet', '-print_format', 'json', 
        '-show_format', input_file
    ]
    result = subprocess.check_output(cmd).decode('utf-8')
    data = json.loads(result)
    duration = float(data['format']['duration'])
    size_bytes = int(data['format']['size'])
    return duration, size_bytes

def split_video(input_file, target_size_mb=90):
    try:
        duration, size_bytes = get_video_info(input_file)
        size_mb = size_bytes / (1024 * 1024)
        
        # 如果文件小于目标大小，直接跳过
        if size_mb <= target_size_mb:
            return

        print(f"\n🔎 发现大文件: {input_file} ({size_mb:.2f}MB)")
        
        num_chunks = math.ceil(size_mb / target_size_mb)
        chunk_duration = duration / num_chunks
        
        file_base = os.path.splitext(input_file)[0]
        file_ext = os.path.splitext(input_file)[1]
        
        # 输出格式：原文件名_01.mp4, 原文件名_02.mp4
        # %02d 表示两位数字编号
        output_pattern = f"{file_base}_%02d{file_ext}"

        print(f"🎬 正在切割为 {num_chunks} 段...")
        
        cmd = [
            'ffmpeg', '-i', input_file,
            '-f', 'segment',
            '-segment_time', str(chunk_duration),
            '-reset_timestamps', '1',
            '-c:v', 'copy', # 视频流直接拷贝
            '-c:a', 'copy', # 音频流直接拷贝
            output_pattern
        ]
        
        subprocess.run(cmd, check=True, capture_output=True)
        print(f"✅ 切割完成: {file_base}")
        
    except Exception as e:
        print(f"❌ 处理 {input_file} 时出错: {e}")

def main():
    # 获取脚本所在的当前目录
# 这一行是关键修改：强制锁定脚本所在目录
    current_dir = os.path.dirname(os.path.abspath(__file__))
    
    print(f"📂 当前扫描目录: {current_dir}")
    print("⏳ 正在搜索超过 90MB 的 MP4 文件...")

    files = [f for f in os.listdir(current_dir) if f.lower().endswith('.mp4')]
    
    found_any = False
    for file in files:
            # 更加精准的排除逻辑：只有文件名末尾是 _数字.mp4 的才认为是切片
            # 比如排除 "video_01.mp4"，但不排除 "record_2026.mp4"
            import re
            if re.search(r'_\d{2}\.mp4$', file.lower()):
                continue
                
            # 显式拼接完整路径，防止 ffmpeg 找不到文件
            full_path = os.path.join(current_dir, file)
            split_video(full_path)
            found_any = True
        
    if not found_any:
        print("查无此类文件或已全部处理。")
    
    print("\n✨ 所有任务已结束。")
    input("按回车键关闭窗口...")

if __name__ == "__main__":
    main()