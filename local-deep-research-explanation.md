# Local Deep Research: Source Explanation

## 1) Source Breakdown and Customization
### Overall structure
- src/local_deep_research: Mã nguồn backend chính (web app, pipeline research, LLM providers, settings, database, scheduler).
- src/local_deep_research/web: Flask + Socket.IO + route xử lý UI/API.
- src/local_deep_research/web/static: Frontend source (JS/CSS), build bằng Vite.
- docs: Tài liệu vận hành, cấu hình, troubleshooting.
- docker-compose.yml: Stack runtime mặc định (local-deep-research, ollama, searxng).
- setup.sh: Script vòng đời runtime thống nhất với --up, --down, --clean.
- .env (ở root repo): File biến môi trường dùng khi chạy thực tế.
- src/local_deep_research/defaults: Default settings và mẫu biến môi trường (template, không phải file runtime chính).

### Key customization points
- Model/config paths (relative):
  - src/local_deep_research/defaults/default_settings.json
  - src/local_deep_research/defaults/.env.template
  - docs/CONFIGURATION.md
- Provider/model routing files (relative):
  - src/local_deep_research/llm/providers/openai_base.py
  - src/local_deep_research/llm/providers/implementations/custom_openai_endpoint.py
  - src/local_deep_research/llm/providers/implementations/ollama.py
- Embedding provider/runtime params (relative):
  - src/local_deep_research/embeddings/embeddings_config.py
  - src/local_deep_research/embeddings/providers/implementations/openai.py
  - src/local_deep_research/embeddings/providers/implementations/ollama.py
- UI files and behavior (relative):
  - src/local_deep_research/web/utils/vite_helper.py
  - src/local_deep_research/web/templates/base.html
  - src/local_deep_research/web/static/js/app.js
  - vite.config.js

## 2) System Startup Guide
> Run all commands below after cd into repository root.

### Prerequisites
- Docker + Docker Compose plugin (hoặc docker-compose).
- Bash (Git Bash/WSL trên Windows, bash native trên Linux).
- Python 3.12+ và Node.js 24+ (script sẽ dùng để dựng/cập nhật môi trường local).
- File .env đặt tại root repo (khuyến nghị) để khóa cấu hình runtime theo môi trường.

Preflight checks tự động trong setup.sh:
- Script tự kiểm tra tool bắt buộc trước khi startup: docker, docker compose, Python launcher, npm/node.
- Script tự kiểm tra phiên bản tối thiểu trước khi chạy:
  - Python >= 3.12
  - Node.js >= 24
  - Docker Compose >= 1.29

Lưu ý quan trọng về vị trí .env:
- Dùng file runtime tại .env (root repo).
- src/local_deep_research/defaults/.env.template chỉ là mẫu để copy.
- Không đặt file chạy thực tế trong src/local_deep_research/defaults/.

Biến môi trường quan trọng trong .env:
- LDR_REMOTE_ONLY=1: Bật chế độ remote-only để không pull/chạy Ollama local.
- LDR_LLM_PROVIDER: Chọn provider (ví dụ openai_endpoint khi dùng NVIDIA API).
- LDR_LLM_OPENAI_ENDPOINT_URL: URL endpoint OpenAI-compatible.
- LDR_LLM_OPENAI_ENDPOINT_API_KEY: API key cho endpoint.
- LDR_LLM_MODEL: Model ID dùng cho nghiên cứu.
- LDR_APP_ALLOW_REGISTRATIONS: Cho phép tạo tài khoản mới qua UI (`true`/`false`). Nếu `false` thì chỉ user đã có sẵn mới đăng nhập được.
- Tùy chọn embeddings:
  - LDR_EMBEDDINGS_PROVIDER
  - LDR_EMBEDDINGS_OPENAI_BASE_URL
  - LDR_EMBEDDINGS_OPENAI_API_KEY
  - LDR_EMBEDDINGS_OPENAI_MODEL

### Windows (PowerShell)
```powershell
# Start
bash ./setup.sh --up

# Stop
bash ./setup.sh --down

# Clean
bash ./setup.sh --clean
```

### Linux (bash)
```bash
# Start
./setup.sh --up

# Stop
./setup.sh --down

# Clean
./setup.sh --clean
```

### What startup does
1. Chạy preflight checks (tool + version) và chuẩn bị thư mục runtime tại .runtime.
2. Load biến môi trường từ .env (nếu có).
3. Tạo hoặc tái sử dụng .venv, cài PDM nếu thiếu.
4. Chỉ cài lại dependency khi hash lockfile thay đổi:
   - Python: pyproject.toml + pdm.lock
   - Node: package.json + package-lock.json
5. Tự dò port trống cho backend (5000-5099) và frontend (5173-5273).
6. Sinh file override động .runtime/docker-compose.runtime.yml để map port backend và nạp .env vào service local-deep-research.
7. Start Docker services và start Vite dev server nền.
8. Nếu frontend gặp lỗi port đã bị chiếm tại thời điểm start, script tự tăng port và retry (giới hạn số lần).
9. Lưu trạng thái runtime vào file quản lý tập trung:
  - .runtime/ports.env
  - .runtime/frontend.pid
  - .runtime/frontend.log

### Important safety note for --clean
- setup.sh --clean sẽ gọi docker compose down -v.
- down -v xóa Docker volumes (bao gồm ldr_data), đồng nghĩa mất user/auth DB và dữ liệu đã lưu trong volume.
- Chỉ dùng --clean khi bạn chấp nhận reset dữ liệu.

## 3) UI Usage Guide
### Open UI
1. Chạy startup bằng setup.sh --up.
2. Đọc UI URL được in trong terminal (backend web URL, thường là http://localhost:5000 hoặc port kế tiếp).
3. Mở URL đó trên trình duyệt.

Lưu ý:
- Dùng UI URL của backend để thao tác ứng dụng.
- Vite URL chỉ phục vụ assets/dev frontend, không phải URL chính để dùng app.

### Login / Register
1. Truy cập `/auth/login` (thường được redirect tự động khi chưa có session).
2. Nếu đã có tài khoản: nhập username/password để đăng nhập.
3. Nếu chưa có tài khoản:
- Khi `LDR_APP_ALLOW_REGISTRATIONS=true`: bấm Register here hoặc vào `/auth/register` để tạo tài khoản mới.
- Khi `LDR_APP_ALLOW_REGISTRATIONS=false`: không thể tự đăng ký, cần tài khoản có sẵn.
4. Mỗi user có database mã hóa riêng theo password đã tạo. Quên password sẽ không thể mở lại dữ liệu cũ của user đó.

### Quick path (chạy research nhanh)
1. Vào New Research và nhập câu hỏi.
2. Kiểm tra Model Provider + Model (nếu không bị env lock).
3. Chọn Search Engine.
4. Bấm Start Research và theo dõi progress realtime.
5. Khi hoàn tất, mở report, citations, rồi export nếu cần.

### Khi dùng Search Engine = Library (Collection)
Luồng đúng để collection hoạt động ổn định:
1. Đảm bảo tài liệu đã nằm trong collection trong Library.
2. Bấm Sync Library để đồng bộ metadata/file vào Library DB.
3. Chạy Index cho collection (để tạo/refresh embedding index).
4. Quay lại New Research, chọn đúng mục `Tên collection (Collection)` trong Search Engine.
5. Start Research.

Cách kiểm tra đã dùng đúng collection:
- Progress/log nên hiển thị search tool dạng `collection_<uuid>`.
- Nếu thấy fallback về `auto` hoặc `searxng` thì engine collection không được resolve đúng tại thời điểm chạy.

Lưu ý với strategy `langgraph-agent`:
- UI có thể hiển thị tên tool là `web_search`, nhưng backend vẫn có thể đang chạy engine collection.
- Dấu hiệu đáng tin là search tool/engine thực tế trong progress/log runtime.

### Upload PDF đúng luồng
Phân biệt 2 thao tác dễ nhầm:
- Add PDFs ở New Research: chỉ bơm text vào query cho phiên hiện tại, không lưu vào Library.
- Import vào Library: cần đi qua Downloads/Collection flow.

Để PDF xuất hiện trong Library:
1. Chạy research có sources.
2. Vào Downloads/Download Manager.
3. Chọn item có `PDFs Available > 0` rồi bấm Get PDFs.
4. Vào Library, chạy Sync Library.
5. Chạy Index cho collection vừa cập nhật.

Nếu `Total Sources = 0` và `PDFs Available = 0` thì chưa có gì để đưa vào Library.

### Option meanings (thực tế hay dùng)
- LLM Provider: định tuyến backend model (local hoặc API-hosted).
- LLM Model: model chính dùng để lập luận/tổng hợp.
- Search Engine: quyết định nguồn dữ liệu đầu vào (web/academic/library/collection).
- Strategy: cách hệ thống điều phối tìm kiếm và tổng hợp (ảnh hưởng tốc độ/chất lượng/cách gọi tool).
- Iterations + Questions per iteration: độ sâu và độ rộng tìm kiếm; tăng sẽ tốn thời gian và token hơn.

Kết quả kỳ vọng:
- Có report kèm citations.
- Theo dõi được tiến trình realtime.
- Export được đầu ra theo định dạng hỗ trợ.

## 4) Logs and Troubleshooting
### Windows (PowerShell)
```powershell
# All services (compose stack)
docker compose -f docker-compose.yml -f .runtime/docker-compose.runtime.yml logs -f

# Per service
docker compose -f docker-compose.yml -f .runtime/docker-compose.runtime.yml logs -f local-deep-research
docker compose -f docker-compose.yml -f .runtime/docker-compose.runtime.yml logs -f searxng

# Frontend log
Get-Content .\.runtime\frontend.log -Wait

# Runtime ports (backend/frontend)
Get-Content .\.runtime\ports.env
```

### Linux (bash)
```bash
# All services (compose stack)
docker compose -f docker-compose.yml -f .runtime/docker-compose.runtime.yml logs -f

# Per service
docker compose -f docker-compose.yml -f .runtime/docker-compose.runtime.yml logs -f local-deep-research
docker compose -f docker-compose.yml -f .runtime/docker-compose.runtime.yml logs -f searxng

# Frontend log
tail -f .runtime/frontend.log

# Runtime ports (backend/frontend)
cat .runtime/ports.env
```

Cách dừng tail logs:
- Nhấn Ctrl + C ở terminal đang theo dõi logs.

Một số kiểm tra nhanh khi lỗi startup:
- setup.sh --up báo thiếu command: cài Docker/Python/Node/Bash theo prerequisites.
- setup.sh --up fail preflight version: nâng cấp Python/Node/Compose theo ngưỡng tối thiểu script yêu cầu.
- Lỗi kết nối model API: kiểm tra LDR_LLM_OPENAI_ENDPOINT_URL, LDR_LLM_OPENAI_ENDPOINT_API_KEY, LDR_LLM_MODEL.
- New Research chạy được nhưng Settings/Configuration hiển thị model sai: hard refresh trình duyệt (Ctrl+F5). Bản vá mới đã đồng bộ giá trị khởi tạo dropdown với setting thực tế.
- Đang dùng NVIDIA API nhưng vẫn thấy pull/chạy Ollama: kiểm tra LDR_REMOTE_ONLY=1 trong .env rồi chạy lại setup.sh --down và setup.sh --up.
- Không đổi được provider/model trong Settings: kiểm tra có đang set LDR_LLM_PROVIDER hoặc LDR_LLM_MODEL trong .env không. Nếu có, UI sẽ bị lock theo env override (cố ý).
- Không đăng ký được tài khoản mới: kiểm tra `LDR_APP_ALLOW_REGISTRATIONS` trong .env; nếu đang `false` thì cần bật `true`, restart stack, tạo user đầu tiên, rồi có thể tắt lại.
- Đăng ký/login báo Too many requests: đây là rate-limit theo IP. Có thể restart service local-deep-research để reset bộ đếm trong memory, hoặc chỉnh các biến LDR_SECURITY_RATE_LIMIT_* / LDR_DISABLE_RATE_LIMITING cho môi trường dev.
- Frontend báo port bận: script sẽ tự retry port kế tiếp; kiểm tra port cuối cùng trong .runtime/ports.env.
- UI không tải asset đúng: kiểm tra frontend log trong .runtime/frontend.log.
- Không vào được app: kiểm tra backend port được in sau khi --up và xem compose logs service local-deep-research.

## 5) Core Flow Summary
### Main pipeline
1. API/web layer nhận yêu cầu nghiên cứu từ UI.
2. Hệ thống chọn provider/model theo settings + env override.
3. Engine tìm kiếm thu thập nguồn dữ liệu (web/academic/library).
4. Pipeline tổng hợp kiến thức và tạo báo cáo có citation.
5. Kết quả được lưu vào storage nội bộ và trả về UI qua API/realtime updates.

### Core components
- Redis: Không phải thành phần bắt buộc trong stack mặc định hiện tại của dự án.
- Storage: Chủ yếu dùng volume/local data directory (ví dụ ldr_data trong Docker) và database nội bộ để lưu trạng thái, cấu hình, lịch sử nghiên cứu.
- WebSocket: Dùng Flask-SocketIO để stream tiến trình và trạng thái runtime về UI theo thời gian thực.

### Inputs/Outputs
- Inputs:
  - Câu hỏi nghiên cứu từ người dùng.
  - Cấu hình model/provider/search engine.
  - Tùy chọn báo cáo và tham số chạy.
- Outputs:
  - Báo cáo nghiên cứu kèm citation.
  - Trạng thái tiến trình realtime trên UI.
  - Dữ liệu lịch sử/kết quả lưu trong storage nội bộ.
