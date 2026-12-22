# Agent Command Desktop (macOS & Windows)

Phần mềm desktop đa nền tảng (**macOS** & **Windows PC**) để điều khiển hệ thống **AI Agent** (**Antigravity IDE/CLI**, **Hermes Agent**, **DeepSeek Harness**) trên nhiều máy (Mac, PC Windows, Ubuntu Server) qua **Agent Command Gateway** (`https://agent.hoangquoc.click` hoặc Gateway cục bộ `http://127.0.0.1:8765`).

## Tính năng chính
- **Đa máy qua 1 Hub Relay duy nhất**: Chuyển nhanh giữa Mac mini, Windows PC, Ubuntu Server ngay trên thanh bên.
- **3 AI Engine tích hợp**: Antigravity IDE/CLI (kèm quản lý đa tài khoản OAuth & Model Quota), Hermes Agent (kèm Profiles), DeepSeek Harness (`dsh`).
- **Tự động phát hiện Gateway cục bộ**: Tự đọc `~/.agent-command/gateway.env` (macOS) hoặc `%USERPROFILE%\.agent-command\gateway.env` (Windows) và kiểm tra `127.0.0.1:8765`.
- **Trải nghiệm Desktop chuẩn Native**:
  - Giao diện 2 cột kéo giãn linh hoạt (Resizable Sidebar) & ẩn/hiện sidebar.
  - Menu Bar native trên macOS & bộ phím tắt trên cả macOS / Windows:
    - `Cmd/Ctrl + N`: Tạo phiên mới
    - `Cmd/Ctrl + K`: Tìm kiếm phiên
    - `Cmd/Ctrl + B`: Ẩn/hiện thanh bên
    - `Cmd/Ctrl + R`: Đồng bộ tất cả Engine
    - `Cmd/Ctrl + ,`: Mở Cài đặt & Máy chủ
    - `Enter` gửi lệnh / `Shift + Enter` xuống dòng (có thể tùy chỉnh trong Cài đặt).
  - Giao diện **Quiet Luxury** hỗ trợ 3 chế độ **Theo hệ thống / Sáng / Tối**.
  - Phát âm thanh giọng nói **VieNeu-TTS / Edge Neural** từ Gateway trên cả macOS và Windows.
  - Thông báo Desktop khi Agent hoàn tất hoặc cần phê duyệt lệnh.

## Chạy & Đóng gói trên macOS
```bash
# Chạy thử trực tiếp
flutter run -d macos

# Đóng gói bản Release (.app & .dmg tại dist/AgentCommand-macOS.dmg)
chmod +x scripts/build_macos.sh
./scripts/build_macos.sh
```

## Chạy & Đóng gói trên Windows PC
### Cách 1: Build tự động bằng GitHub Actions (không cần cài Flutter trên PC)
1. Push thư mục dự án này lên repository GitHub.
2. Vào tab **Actions → Build Agent Command Desktop (macOS & Windows) → Run workflow**.
3. Tải artifact **AgentCommand-Windows-x64** (`AgentCommand-Windows-x64.zip`), giải nén và chạy `agent_command_desktop.exe`.

### Cách 2: Build trực tiếp trên PC Windows (PowerShell)
Yêu cầu cài Flutter Windows SDK + Visual Studio (Desktop development with C++):
```powershell
.\scripts\build_windows.ps1
```
Kết quả nằm tại `dist\AgentCommand-Windows-x64.zip` và `build\windows\x64\runner\Release\agent_command_desktop.exe`.
