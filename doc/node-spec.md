# Rust ROS 2 node 規範

> 規格：ycpss91255-lab/ros_node-rs#2｜架構決策：ycpss91255-lab/vision_system#1（D9、D10、D23、D28、D46、D49、D50）

## 目的

讓不同人（或不同 agent）寫的 Rust ROS 2 node 有一致的外部行為：命名、namespace、參數、QoS、log、錯誤處理、生命週期、健康檢查與目錄結構。範本（ros_node-rs#1）照本規範實作，並以測試檢查本規範中可自動檢查的項目。

## 適用範圍

- 任何以 Rust（rclrs）撰寫的 ROS 2 node，**不限 vision**，也不限被 pipeline_scheduler 指揮的 node（D50）。
- 被排程器指揮所需的部分（`StepCommand`、`StepStatus`、接線公告）不在本文件，見「範圍外」。
- 第三方 ROS 套件不在範圍內（D10）。

**原則：以現成規範為基礎，只寫我們不同或補充的地方。** 下文沒寫到的事項，一律照「採用的外部規範」。

## 採用的外部規範

- Autoware ROS node 規範（各子頁如下；總覽頁 `.../ros-nodes/` 於 2026-12-08 回 404，舊網域會 301 轉到 `docs.autoware.org`）：
  - [topic-namespaces](https://autowarefoundation.github.io/autoware-documentation/main/contributing/coding-guidelines/ros-nodes/topic-namespaces/)
  - [parameters](https://autowarefoundation.github.io/autoware-documentation/main/contributing/coding-guidelines/ros-nodes/parameters/)
  - [console-logging](https://autowarefoundation.github.io/autoware-documentation/main/contributing/coding-guidelines/ros-nodes/console-logging/)
  - [message-guidelines](https://autowarefoundation.github.io/autoware-documentation/main/contributing/coding-guidelines/ros-nodes/message-guidelines/)
  - [directory-structure](https://autowarefoundation.github.io/autoware-documentation/main/contributing/coding-guidelines/ros-nodes/directory-structure/)
  - [launch-files](https://autowarefoundation.github.io/autoware-documentation/main/contributing/coding-guidelines/ros-nodes/launch-files/)
- ROS 2 topic 與 service 命名：https://design.ros2.org/articles/topic_and_service_names.html
- REP 144（套件命名）：https://ros.org/reps/rep-0144.html
- REP 103（單位與座標慣例）：https://ros.org/reps/rep-0103.html
- REP 105（mobile platform 座標系）：https://ros.org/reps/rep-0105.html
- REP 2003（感測器資料與 map 的 QoS）：https://ros.org/reps/rep-2003.html
- REP 2004（套件品質等級）：https://ros.org/reps/rep-2004.html

message 的定義與欄位規則照 Autoware message-guidelines；使用者介面的 `.msg`／`.srv` 放在 `vision_interfaces`（D23），不在本規範範圍。launch 檔照 Autoware launch-files。

本文範例的模組一律以 `seggpt_rs`、namespace `/vision` 示意。

## topic 命名

規定：

- node 必須支援 namespace，**不得發布到全域 topic**（不得用 `/` 開頭的絕對名稱寫死在程式裡）。
- node 之間的資料 topic 用 private 名稱：輸入 `~/input/<port>`、輸出 `~/output/<port>`；除錯與視覺化用 `~/debug/...`。
- `<port>` 用 snake_case，照 ROS 2 topic 命名規則。

**我們不同的地方**：Autoware 的 `~/input`、`~/output` 只是名稱慣例；我們把它當成「預設值」，實際名稱可依「topic 名稱覆蓋」一節的分層覆蓋（D46、D50）。其他照搬 Autoware topic-namespaces 與 ROS 2 topic 命名。

範例（node `seggpt_rs` 跑在 namespace `/vision`）：

| 程式內名稱 | 展開後 |
|---|---|
| `~/input/frame` | `/vision/seggpt_rs/input/frame` |
| `~/output/mask` | `/vision/seggpt_rs/output/mask` |
| `~/debug/overlay` | `/vision/seggpt_rs/debug/overlay` |

來源：Autoware topic-namespaces、ROS 2 topic 與 service 命名。

## topic 名稱覆蓋

規定：每個 port 的實際 topic 依下列四層決定，**後面的蓋過前面的**，每一層都要有測試（ros_node-rs#2 驗收關卡）。

1. 預設：自動展開的 `~/input/<port>`、`~/output/<port>`。例：`~/input/frame` → `/vision/seggpt_rs/input/frame`。
2. 參數檔：`topics.input.<port>`、`topics.output.<port>`；repo 內的預設參數檔 < 部署用參數檔（見「參數分層」）。
   ```yaml
   /**:
     ros__parameters:
       topics:
         input:
           frame: /cam1/image
   ```
3. 啟動時：ROS param 或 ROS 原生 remap。
   - ROS param：`ros2 run seggpt_rs seggpt_rs --ros-args -p topics.input.frame:=/cam2/image -r __ns:=/vision`
   - remap：`ros2 run seggpt_rs seggpt_rs --ros-args -r __ns:=/vision -r ~/input/frame:=/cam2/image`
4. 排程器的**接線公告**（可選）：執行中切換 topic、不用重啟 node。本規範**只定義掛點**：ROS 外層在合併完第 1–3 層後，保留一個「外部來源可在執行中改寫 port → topic 對應並重建 publisher／subscriber」的介面；接線公告的訊息格式與行為由 pipeline_scheduler 的可選套件提供（D50），不在本規範範圍。

**remap 與 param 同時給時的優先順序：待確認。** 規格只把兩者並列在第 3 層，沒有定義誰優先（例如同時給 `-p topics.input.frame:=/a` 與 `-r ~/input/frame:=/b`）。另外，ROS remap 是作用在「實際傳給 rcl 的名稱」上：若外層把 param 解析出的 `/a` 直接拿去建立 subscriber，則 `~/input/frame` 的 remap 規則不會命中。實作前需決定，見「待確認」。

**我們不同的地方**：Autoware 與 ROS 2 只有 remap 一種覆蓋方式；我們額外加入參數檔 `topics.*` 與（可選的）排程器接線公告兩層，合併邏輯寫在 ROS 外層，核心只拿到合併後的 topic 名稱（D9、D46、D50）。

來源：D46、D50。

## node 名稱

規定：

- node 名稱等於模組名稱，snake_case（ROS 名稱不允許 `-`；例：repo `seggpt-rs` 的 node 名稱為 `seggpt_rs`）。
- 同一模組跑多份時，以 namespace 區分，不改 node 名稱：
  ```sh
  ros2 run seggpt_rs seggpt_rs --ros-args -r __ns:=/vision/left
  ros2 run seggpt_rs seggpt_rs --ros-args -r __ns:=/vision/right
  ```
- 套件名稱照 REP 144。

**我們不同的地方**：無，照搬 Autoware 與 ROS 2 命名；只補充「多份以 namespace 區分、不改 node 名」這條使用方式。

來源：Autoware、ROS 2 topic 與 service 命名、REP 144。

## 參數

規定：

- 預設值**只**放在 repo 內的 `config/<node>.param.yaml`。
- 程式只**宣告**參數、**不給預設值**；參數檔缺值時 node 啟動失敗並以 log 說明缺哪個參數。
- 參數檔頂層使用 `/**:` 加 `ros__parameters`，讓 node 被 remap 或改 namespace 後仍適用。
- 每個參數檔附 JSON Schema：`schema/<node>.schema.json`，CI 驗證參數檔能通過 schema（驗收關卡）。
- 參數名稱用 snake_case，以 `.` 分組（例：`topics.input.frame`）。

**我們不同的地方**：Autoware parameters 已要求 param.yaml + schema、不在程式內寫預設值；我們照搬，並補充：(1) 參數檔路徑固定為 `config/<node>.param.yaml`、schema 固定為 `schema/<node>.schema.json`；(2) 「程式內沒有以預設值宣告參數」由 CI 的 `gate` 檢查。

範例 `config/seggpt_rs.param.yaml`：

```yaml
/**:
  ros__parameters:
    topics:
      input:
        frame: ~/input/frame
      output:
        mask: ~/output/mask
    score_threshold: 0.5
```

範例 `schema/seggpt_rs.schema.json`（Autoware 格式）：

```json
{
  "$schema": "http://json-schema.org/draft-07/schema#",
  "title": "Parameters for seggpt_rs",
  "type": "object",
  "definitions": {
    "seggpt_rs": {
      "type": "object",
      "properties": {
        "score_threshold": { "type": "number", "minimum": 0.0, "maximum": 1.0 }
      },
      "required": ["score_threshold"]
    }
  },
  "properties": {
    "/**": {
      "type": "object",
      "properties": {
        "ros__parameters": { "$ref": "#/definitions/seggpt_rs" }
      },
      "required": ["ros__parameters"]
    }
  },
  "required": ["/**"],
  "additionalProperties": false
}
```

頂層的 `"additionalProperties": false` 讓 schema 本身拒絕 `/**` 以外的頂層 key（例如寫死 node 名稱的 `seggpt_rs:`），不靠工具另外檢查。

驗證指令（在 devel-test 映像內執行；CI 的 `gate` 也跑這個）：`script/lint/param_schema.sh --repo .`，會以 `schema/<node>.schema.json` 檢查每個 `config/<node>.param.yaml`，缺 schema 也算失敗。

Rust 片段（示意；rclrs 的確切 API 以範本 #1 實作時所用版本為準）：

```rust
// 只宣告、不給預設值：參數檔缺值時宣告失敗，node 以錯誤結束啟動
let score_threshold = node
    .declare_parameter::<f64>("score_threshold")
    .mandatory()?;
```

來源：Autoware parameters、D50。

## 參數分層

規定：同一參數依下列順序合併，後面的蓋過前面的：

1. repo 內的預設參數檔 `config/<node>.param.yaml`
2. 部署用的參數檔（由部署端提供）
3. 啟動時指定的 ROS param（`-p`）
4. （僅適用 topic 名稱）排程器接線公告，見「topic 名稱覆蓋」

合併在 ROS 外層完成，核心只拿到合併後的設定（D9）。

```sh
ros2 run seggpt_rs seggpt_rs --ros-args \
  --params-file config/seggpt_rs.param.yaml \
  --params-file /deploy/seggpt_rs.param.yaml \
  -p score_threshold:=0.7
```

ROS 2（rcl）把 `--params-file` 與 `-p` 依命令列出現順序寫入同一份參數覆蓋表，**後出現的蓋過先出現的，不分是檔案還是 `-p`**（rcl `src/rcl/arguments.c`，2026-12-08 確認）。因此前三層可用 ROS 原生機制達成，前提是外層／launch 依上例順序排列：repo 預設檔 → 部署檔 → `-p`。另：參數檔中指名 node 的區塊與 `/**` 區塊之間的優先順序由 client library 決定，rclrs 的行為**未驗證**。

**我們不同的地方**：Autoware 只有單一 param.yaml；我們固定為「repo 預設 < 部署 < 啟動 param」三層，並規定核心不得自己讀參數檔或 ROS param，只收合併後的設定結構（D9、D50）。`module.toml` 與排程器的 `config.toml` 不是 ROS param，維持 TOML，不在此分層內（D50）。

來源：D9、D46、D50。

## QoS

規定：

- 每個 publisher／subscriber **明確設定 QoS**，不依賴 rclrs 或 RMW 的預設值。
- 感測器資料（影像、點雲等）依 REP 2003：感測器驅動以 `SystemDefaultsQoS` 發布；直接消費感測器資料的 subscriber 用 `SensorDataQoS`（best effort）。REP 2003 不規範驅動之後各處理階段之間的 QoS，這部分**待確認**。
- QoS 可由參數覆蓋；參數名稱的具體格式**待確認**（以下為示意，不是定案）：
  ```yaml
  /**:
    ros__parameters:
      qos:
        input:
          frame:
            reliability: best_effort
            depth: 1
  ```

**我們不同的地方**：REP 2003 只規範感測器資料與 map 的 QoS；我們補充「所有 endpoint 都要明確寫 QoS」與「QoS 可由參數覆蓋」。

Rust 片段（示意）：

```rust
let sub = node.create_subscription::<sensor_msgs::msg::Image, _>(
    frame_topic.as_str().qos(rclrs::QOS_PROFILE_SENSOR_DATA),
    move |msg: sensor_msgs::msg::Image| { /* ... */ },
)?;
```

來源：REP 2003。

## 單位與座標

規定：單位用 SI（REP 103），座標系與 frame 命名依 REP 105。相機在機器人上的外參由機器人的 tf 負責（D28），node 不自行寫死外參。

**我們不同的地方**：無，照搬 REP 103、REP 105。

範例：距離用 m、角度用 rad、時間用 s；影像光學座標系用 `*_optical_frame`（z 向前、x 向右、y 向下）。

來源：REP 103、REP 105。

## log

規定：

- 等級用法依 Autoware console-logging（DEBUG／INFO／WARN／ERROR／FATAL 的使用時機）。
- 重複出現的訊息要限流（throttle）或只記一次（once），避免洗版。
- **核心 crate 不依賴 ROS 的 logging**，改用 Rust 的 `log` 或 `tracing`；由 ROS 外層轉接到 ROS logging（rosout）。

**我們不同的地方**：Autoware 假設 node 直接用 rclcpp 的 logging macro；我們把核心與外層分開，核心只用 `log`／`tracing`，外層負責轉接（D9）。

Rust 片段（核心，示意）：

```rust
// core crate：不依賴 rclrs
tracing::warn!(port = "frame", "input frame dropped: decode failed");
```

外層把 `tracing` 事件轉成 ROS log（等級對應：trace/debug→DEBUG、info→INFO、warn→WARN、error→ERROR）。

來源：Autoware console-logging、D9。

## 錯誤處理

規定：

- 單筆資料處理失敗**不得讓 node 結束**（不得 `panic!`／`unwrap` 在資料路徑上、不得 `std::process::exit`）。
- 失敗時以 log 說明原因（含 port、原因），重複錯誤依「log」一節限流；若該 node 有狀態回報機制，同時回報。
- 啟動階段（參數缺漏、schema 不符、無法建立 endpoint）的失敗行為：**待確認（規格未定）**，見「待確認」第 10 項。草案：可以失敗結束，結束碼非 0，並以 log 說明原因。

**我們不同的地方**：此項沒有對應的外部規範，為我們補充。「狀態回報」的具體機制（例如 `diagnostic_msgs`）本規範未定，見「待確認」。

範例：

```rust
match core.process(frame) {
    Ok(mask) => publisher.publish(to_msg(mask))?,
    Err(e) => log_warn!(node.logger().throttle(Duration::from_secs(1)), "process failed: {e}"),
}
```

（示意；限流 API 以範本採用的 rclrs 版本為準。）

來源：無（我們補充）。

## 生命週期

規定：第一版用**一般 node**（非 lifecycle node）；初始化（參數宣告與驗證、endpoint 建立、核心初始化）全部完成後才回報就緒（見「就緒與健康檢查」）。日後 rclrs 原生支援 lifecycle node 時再改。

**我們不同的地方**：ROS 2 提供 managed（lifecycle）node；我們因 rclrs 尚未原生支援而暫不採用。

確認方式與結果（確認日期 2026-12-08）：

- crates.io 上 `rclrs` 最新版本為 0.8.0（GitHub release `v0.8.0`，2026-09-23）。
- 在 `ros2-rust/ros2_rust` 的 `main` 分支原始碼樹中搜尋路徑含 `lifecycle` 的檔案：無。
- 上游 issue ros2-rust/ros2_rust#296「Implement lifecycle nodes」（2022-11-29 開立）於確認日仍為 open。
- 第三方 crate `rosrustext_rosrs` 宣稱在 rclrs 上提供 lifecycle（`LifecycleNode::create`）與參數功能；其支援的 ROS distro（規格寫「以 Jazzy 為主」）本次**未逐一驗證**。
- GitHub release `v0.8.0` 的 release note 全文未提及 lifecycle（新增項目為 Lyrical 支援、參數 callback、re-export 訊息等）。

重新確認時，照上列步驟（crates.io 版本、原始碼樹、#296 狀態）重做並更新本節日期。

來源：無（我們補充）；ros2-rust/ros2_rust#296。

## 就緒與健康檢查

規定：

- 每個 node 的容器內提供一個可執行的**檢查指令**：node 就緒時結束碼為 0，未就緒或異常時非 0。
- 「就緒」＝「生命週期」一節的初始化全部完成。
- 此指令供 base 的 Docker healthcheck 使用，對齊 ycpss91255-lab/base#1627（TOML 支援 `healthcheck` 與 `depends_on: condition: service_healthy`）與其子項 ycpss91255-lab/base#1940（每個 service 可選的 `healthcheck` 表：`test`、`interval`、`timeout`、`retries`、`start_period`）。兩者於 2026-12-08 仍為 open。

**我們不同的地方**：此項沒有對應的外部規範，為我們補充。

範例（指令名稱與判斷機制為示意，待確認）：

```toml
# base 的 TOML（依 base#1940 的欄位）
[services.seggpt_rs.healthcheck]
test = ["CMD", "seggpt_rs_healthcheck"]
interval = "5s"
timeout = "2s"
retries = 3
start_period = "30s"
```

來源：無（我們補充）；對齊 base#1627、base#1940。

## 核心與外層

規定：

- `core` crate **不得依賴 rclrs 或任何 ROS 套件**（含 `*_msgs`、`rosidl_*`），CI 的 `gate` 檢查（驗收關卡）。
- `ros` crate 的職責清單：**待確認（規格未定）**，見「待確認」第 11 項。草案：`ros` crate 是唯一依賴 rclrs 的 crate，負責參數宣告與分層合併、topic 名稱解析、QoS、訊息轉換、log 轉接、就緒回報。
- 核心用自己的資料型別；ROS message 與核心型別的轉換寫在 `ros` crate。

**我們不同的地方**：Autoware 沒有強制核心與 ROS 分離；我們依 D9 強制分離。

範例（CI 檢查示意）：

```sh
cargo tree -p <node>_core -e normal --prefix none | grep -E '^(rclrs|rosidl|.*_msgs) ' && exit 1 || exit 0
```

來源：D9。

## 目錄結構

規定：參考 Autoware directory-structure，調整為 Cargo workspace：

```text
<repo>/
├── Cargo.toml            # workspace
├── core/                 # 純 Rust 核心，不依賴 ROS
│   ├── Cargo.toml
│   └── src/
├── ros/                  # ROS 外層（rclrs）
│   ├── Cargo.toml
│   └── src/
├── config/<node>.param.yaml
├── schema/<node>.schema.json
├── launch/               # 檔名待確認（規格未定）
├── doc/
└── tests/
```

**我們不同的地方**：Autoware 是單一 C++ 套件（`include/`、`src/`、`CMakeLists.txt`、`package.xml`）；我們改為 `core`、`ros` 兩個 crate 的 Cargo workspace，`config/`、`schema/`、`launch/` 放在 repo 根目錄。`package.xml` 的位置（ROS 2 build 需要）待範本 #1 決定。`launch/` 內的檔名**待確認（規格未定）**，見「待確認」第 12 項；草案為 `launch/<node>.launch.xml`。

來源：Autoware directory-structure。

## 範圍外

- `StepCommand`、`StepStatus` 與接線公告不在本規範範圍，由 ycpss91255-lab/pipeline_scheduler 的可選套件提供（D50）；本規範只在「topic 名稱覆蓋」保留第 4 層的掛點。
- 範本本身的實作（ros_node-rs#1）。
- 第三方 ROS 套件（D10）。

## 待確認

以下為規格未定或與 D 決策有出入之處，未自行定案：

1. **remap 與 ROS param 同時給時的優先順序**（第 3 層內）：規格並列兩者，未定誰優先；也需決定 remap 規則是比對 `~/input/<port>` 還是比對 param 解析後的名稱。
2. **第 1 層預設與「程式不寫預設值」的關係**：topic 第 1 層「自動展開 `~/input/<port>`」本質上是程式內的預設；而 D50 第 4 點與「參數」一節要求預設值只放參數檔。若 repo 預設參數檔必須給 `topics.input.<port>` 的值，第 1 層與第 2 層實際上合一。需決定：(a) `topics.*` 是否為例外、可不出現在參數檔；或 (b) 預設參數檔寫 `~/input/<port>`，第 1 層只是慣例。另 D46 第 1 層仍寫「程式內的預設值」（已註明被 D50 修正），以 D50 為準是否正確請確認。
3. **QoS 覆蓋參數的命名與可覆蓋欄位**（reliability、durability、depth、history…）未定義；REP 2003 只規範「感測器驅動發布」與「直接消費感測器資料」兩端，處理階段之間（例如 `~/output/mask` 到下游）的預設 QoS 未定義。
4. **健康檢查指令的形式**：指令名稱、node 如何對外表達「就緒」（檔案、service、topic、或查詢 node graph）未定義；base#1940、#1627 仍 open，欄位可能變動。
5. **錯誤處理的「狀態回報」機制**：是否統一用 `diagnostic_msgs`／`diagnostic_updater` 或其他，未定義。
6. **第 4 層接線公告可在 config 關閉**（D46）：關閉用的參數名稱，屬本規範還是 pipeline_scheduler 套件定義，未定。
7. **ROS distro**：D43 指定 visualizer 用 Humble，rclrs 0.8.0 的發布公告提到支援 Lyrical；本規範適用的 distro 與 rclrs 版本組合未定。
8. **D49 與 D50 的文件位置**：D49 寫規範放 `rust_ros2_template` 文件，D50 已改名為 `ros_node-rs`；本文件依 D50 放在 `ros_node-rs/doc/node-spec.md`，請確認無誤。
9. **`rosrustext_rosrs` 支援的 distro**：規格寫「以 Jazzy 為主」，本次未驗證。
10. **啟動階段失敗的行為**：規格只規定「處理失敗不得讓 node 結束」，未定義啟動階段（參數缺漏、schema 不符、無法建立 endpoint）是否失敗結束、結束碼為何。
11. **`ros` crate 的職責清單**：規格只規定 `core` 不得依賴 ROS，未列出 `ros` crate 的職責（參數合併、topic 解析、QoS、訊息轉換、log 轉接、就緒回報）。
12. **launch 檔名**：規格只寫 `launch/` 目錄，未定檔名與格式（例如 `<node>.launch.xml`、`.launch.py`）。
