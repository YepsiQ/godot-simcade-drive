# SimcadeDrive — Mimari ve Matematiksel Anayasa (v1.0)

**Lisans:** MIT  
**Hedef Motor:** Godot 4.7+ (Yerleşik Jolt Physics 3D)  
**Dil:** Katı tipli (statically typed) GDScript (`addons/simcade_drive/`)  

---

## 1. Tasarım Kimliği ve Hedef Sürüş Hissi

SimcadeDrive, grafik, kamera, ses ve haritadan **%100 bağımsız**, açık kaynaklı bir Arcade-Simcade araç fiziği çekirdeğidir.

- **Yol Tutuşu ve Tatlı Zorluk:** Viraja fazla hızlı girildiğinde aracın kütlesi dışa itmeli; gaz kesme, kısa fren (trail-braking) ve doğru çizgi her zaman en hızlı yol olmalı.
- **Ağırlık ve Süspansiyon Canlılığı:** Fiziksel gövde stabil kalırken, görsel kasa ve tekerlekler frende burun dalması (dive), gazda arkaya oturma (squat), virajda belirgin yatış (roll) ve tümsek/darbe sarsıntısını doyurucu biçimde hissettirmeli.
- **Darbe Hissi ve Akış Koruması:** Çarpışmalar gerçek kütleyle ağır ve tok hissettirmeli ama tek bir kaza oyuncuyu pinball gibi fırlatmamalı veya hızı sıfırlayıp yarıştan koparmamalı.
- **Birincil Girdi:** Dijital klavye (`0/1` aç/kapa tuşlar) ile kutudan çıktığı gibi akıcı, yüksek beceri tavanlı sürüş; gamepad ve direksiyon aynı çekirdekte ölçeklenir.

---

## 2. Temel Motor ve Jolt Physics Kararları

Godot'un yerleşik `VehicleBody3D` / `VehicleWheel3D` düğümleri kesin olarak kullanılmaz.

- **Fizik Gövdesi:** Dinamik `RigidBody3D`, `custom_integrator = false`, `continuous_cd = true`, `center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM`, `linear_damp = 0.0`, `angular_damp = 0.0`.
- **Zamanlama:** `physics_ticks_per_second = 120` ($\Delta t = 8.33\text{ ms}$) + **3D Physics Interpolation = ON** (`physics_jitter_fix = 0`). Kamera ve görsel katman `get_global_transform_interpolated()` kullanır; ışınlama/reset sonrası `reset_physics_interpolation()` çağrılır.
- **Zorunlu Jolt Proje Ayarları:**
  - `physics/3d/physics_engine = "Jolt Physics"`
  - `simulation/use_enhanced_internal_edge_removal = true`
  - `queries/use_enhanced_internal_edge_removal = true` *(Varsayılan `false`, mutlaka açılmalı)*
  - `motion_queries/use_enhanced_internal_edge_removal = true`
  - `simulation/velocity_steps = 10`, `simulation/position_steps = 4`
- **Harita ve Şasi Topolojisi:**
  - Jolt'un iç kenar temizliği yalnızca **aynı `StaticBody3D` içindeki** kaynaklanmış (welded) kenarlarda çalışır; test pisti ve yol blokları sektör başına tek `StaticBody3D` altında birleştirilir. Bariyer kalınlığı $\ge 0.45\text{ m}$ olur.
  - Araç çarpıştırıcısı keskin köşeli kutu değil, ön/arka tampon altları $20^\circ$ pahlı ve köşeleri yuvarlatılmış tek bir **`ConvexPolygonShape3D`** olur; `PhysicsMaterial` üzerinde `friction = 0.0`, `bounce = 0.0` ayarlanır (duvar sürtünmesini `CollisionGuard` yönetir).

---

## 3. Tekerlek Sorgusu, Süspansiyon ve Ayrık Görsel Şasi

- **Tekerlek Zemin Sorgusu (`IWheelProbe`):**
  - Oyuncu ve yakın yarış araçları: 4× **`ShapeCast3D` (`SphereShape3D`, yarıçap $r \approx 0.85\,R_w$)** — kaldırım ve yol ek yerlerinde pürüzsüz yuvarlanma sağlar.
  - Uzak AI / trafik LOD: Aynı arayüzü uygulayan tek `intersect_ray` modu.
  - **Normal Filtresi:** Temas normali $\mathbf{n}_c$ ile şasi yukarı ekseni $\mathbf{u}$ arasında $\mathbf{n}_c \cdot \mathbf{u} < \cos(45^\circ)$ ise (duvar/dik kenar) süspansiyon kuvveti reddedilir.
- **Frekans Tabanlı Süspansiyon:** Yay ($k$) ve amortisör ($c_{\text{bump}}, c_{\text{rebound}}$) köşe kütlesi, doğal frekans ($f_n \in [1.8, 2.8]\text{ Hz}$) ve asimetrik sönümleme ($\zeta_{\text{rebound}} \approx 1.5\text{–}1.8 \times \zeta_{\text{bump}}$) değerlerinden otomatik türetilir. Sıkışma $x > 0.85\,x_{\max}$ sonrası ilerici bump-stop ve aks bazlı Viraj Denge Çubuğu (ARB) eklenir.
- **Sanal Yük Transferi & Roll-Center:** Fiziksel ağırlık merkezi devrilmeyi önlemek için alçak ($0.28\text{–}0.35\text{ m}$) tutulur; lastik kuvvetleri yükseltilmiş roll-center noktasına uygulanır. Trail-braking ve lift-off etkisinin kaybolmaması için lastik modeline giden $F_z$ değerine analitik sanal yük transferi eklenir.
- **Ayrık Görsel Şasi (`VisualChassisSolver`):** Üstteki 3D araç gövdesi, fizik kutusundan ayrı olarak yerel ivmelerden ($a_{\text{lat}}, a_{\text{long}}$), vites darbesinden ve çarpışma şokundan beslenen **2. derece yay-sönüm osilatörleriyle** (`roll`, `pitch`, `heave`, `impact_shake`) sürülür.

---

## 4. Simcade Lastik, Yarı-Kinematik Tekerlek ve Aktarma Organı

Saf Pacejka ve Brush modelleri elenmiştir.

- **4 Parametreli Analitik $C^1$ Kayma Eğrisi:** Tasarımcının doğrudan kontrol ettiği `peak_slip` ($\alpha_p \approx 7^\circ\text{–}11^\circ$), `peak_mu`, `slide_ratio` ($s \approx 0.75\text{–}0.88$) ve `falloff_width` ile tepede yumuşak platolu, ani spin üretmeyen ilerici tutuş kaybı.
- **Kombine Kayma + Yanal Rezerv:** Normalize kayma elipsi (süper-elips $p \approx 2.4\text{–}2.5$) ve klavye tam gazda arka aksın anında kopmasını önleyen yanal rezerv tabanı ($r_{\text{lat}} \approx 0.30\text{–}0.40$; drift/el freninde $0$).
- **Yük Duyarlılığı ve Kararlılık:** Üstel yük duyarlılığı ($\gamma$), düşük hız tekilliğini yok eden gevşeme uzunluğu (relaxation length) ve **`inverse_inertia_tensor` kullanan etkin atalet sürtünme sınırlayıcısı** (düşük hızda titreme ve yokuşta kayma sıfırlanır).
- **Yarı-Kinematik Tekerlek ve Aktarma Organı:** Kayma oranı $\kappa$ birinci derece gecikmeli durum değişkeni olarak çözülür (120 Hz'de kaya gibi kararlı; ABS, TCS ve yokuşta durma temiz işler). Normalize motor tork eğrisi, yol hızı histerezisli otomatik şanzıman, tek parametreli **Tork Yanlılık Oranı (TBR) diferansiyeli** (FWD / RWD / AWD) ve karesel aero sürükleme/downforce ile 110 HP'den 650+ HP'ye kadar tek çekirdekle ölçeklenir.

---

## 5. Dijital Klavye (`0/1`) Mühendisliği ve Drift

- **Tutuş-Limitli Hız Duyarlı Kilit:** Tam tuş basımı her hızda ön tekerleği tepe kayma açısı bandına taşır; 300 km/sa'te ne ani spin atar ne de kütük gibi kilitlenir.
- **Asimetrik Rampa ve Mikro-Tap:** Yükselme hızı hıza göre ölçeklenir; merkeze dönüş ~1.8×, ters yöne geçiş (opposite-lock) ~2.5× hızlıdır. `GAMMA` ($1.4\text{–}1.6$) eğrisi sayesinde 50 ms'lik kısa tıklamalar hassas şerit ayarı verir.
- **Karşı direksiyon:** Arka aks kayması telemetriye aktarılır. Sürücü yön vermediğinde ve gövde kayması 8°’yi geçtiğinde hafif hizalama devreye girebilir. Sabit drift açısı veya savrulma torku uygulanmaz.
- **4 Durumlu Drift Makinesi (`GRIP` → `DRIFT_ENTRY` → `DRIFT_HOLD` → `RECOVER`):** El freni bırakıldığında arka tutuş tek karede değil `0.25–0.35 s` rampayla geri gelir; bu durumlar telemetri ve sinyaller için kullanılır.

---

## 6. Çarpışma Kalkanı (`CollisionGuard` — `_integrate_forces`)

Jolt'un `get_contact_impulse()` tahminine güvenilmez; darbe analizi bir önceki adımdaki hız ($\mathbf{v}_{\text{pre}}$) ile yatay duvar normali ($\mathbf{n}$) üzerinden yapılır:

- **3 Bölgeli Açısal Tepki:**
  1. **Sıyırma ($< 22^\circ$):** Akıcı wall-slide, düşük sekme ($e \approx 0.05\text{–}0.10$), kontrollü duvar sürtünmesi ve burnu duvara paralel hizalayan hafif düzeltme.
  2. **Eğik Darbe ($22^\circ\text{–}58^\circ$):** Kütlesel savrulma ve orta hız kaybı (%30–50), güçlü görsel şok.
  3. **Kafa Kafaya ($> 58^\circ$):** Tok duruş, düşük sekme (pinball yok), dikey fırlama tavanı ($\Delta v_y \le 1.5\text{ m/s}$).
- **Koruma ve Toparlanma:** Darbe sonrası `0.45 s` açısal hız sönümleme penceresi ($|\omega_y| \le 2.8\text{–}3.2\text{ rad/s}$), araç profilindeki yan darbe, tek taraflı engel ve eğik iniş eşiklerine bağlı takla koruması, ek yeri zıplama filtresi (Seam Guard) ve sert darbe sonrası **`2.0 s` alt vites tork kurtarması + anında vites düşürme**. Araç-araç temaslarında gerçek kütle oranları korunur, oyuncuya yandan/arkadan vurulmalarda spin kırpması uygulanır.

---

## 7. Sıfır Bağımlılık I/O Sözleşmesi ve Veri Modeli

Çekirdek içinde `Input`, `Camera3D`, `AudioStreamPlayer3D`, `GPUParticles3D` veya `MeshInstance3D` referansı **asla** bulunmaz.

- **Girdi (`VehicleInputState`):** `steer`, `throttle`, `brake`, `handbrake`, `shift_request`, `external_boost`, `device_type`.
- **Çıktı (`VehicleTelemetry` + `VisualChassisPose` + Sinyaller):** Hız, RPM, vites, 4 tekerlek temas/kayma/sıkışma, görsel şasi açıları ve `impact_occurred`, `gear_changed`, `drift_state_changed` sinyalleri.
- **İki Seviyeli `VehicleProfile`:** Tasarımcı temel sürüş parametrelerine (`mass_kg`, `drive_type`, `front_split`, `power_hp`, `top_speed_kmh`, `grip`, `balance`, `stability`, `responsiveness`, `drift_ability`, `downforce_kg_at_200`) dokunur; `ProfileCompiler` tüm iç fizik sabitlerini otomatik türetir (uzmanlar için opsiyonel `AdvancedOverrides` alt kaynağı bulunur).
