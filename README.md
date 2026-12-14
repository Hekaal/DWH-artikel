# Membangun *Data Warehouse* Akademik di BigQuery

*Catatan dari mata kuliah Data Warehouse tentang cloud data warehouse, ETL/ELT, physical design, dan data mart.*

## Masalah yang Diselesaikan *Data Warehouse*

Dalam studi kasus ini, data akademik sebuah perguruan tinggi tersebar di beberapa sistem. Nilai tersimpan di SIAKAD, aktivitas belajar di LMS, pembayaran UKT di sistem keuangan, dan data beasiswa masih berupa berkas Excel di bagian kemahasiswaan.

Ketika data tersebut digabungkan, muncul ketidakseragaman format. Status mahasiswa ditulis `Aktif` pada satu sistem dan `AKTIF` pada sistem lain, sedangkan kode program studi ditulis `IF` pada satu sistem dan `Informatika` pada sistem lain. Akibatnya, pertanyaan seperti "berapa rata-rata nilai per program studi selama tiga tahun terakhir dan apakah nilai penerima beasiswa berbeda?" tidak dapat dijawab dengan satu kueri ke SIAKAD karena sebagian datanya berada di sistem lain.

*Data warehouse* (DW) adalah tempat data dari berbagai sistem tersebut diintegrasikan, dibersihkan, dan disimpan beserta riwayatnya. Inmon (2005) menyebut empat karakteristik DW, yaitu *subject-oriented*, *integrated*, *time-variant*, dan *non-volatile*.

Artikel ini menggunakan satu studi kasus, yaitu DW akademik di Google BigQuery, untuk membahas empat tahap: pemilihan platform, pemindahan data melalui ETL atau ELT, perancangan tabel fisik, dan penyajian data melalui *data mart*. Seluruh contoh SQL dapat dijalankan di BigQuery Sandbox.

## *Cloud Data Warehouse*

DW dapat dibangun dengan RDBMS umum seperti PostgreSQL atau MySQL. Kendalanya muncul ketika volume data bertambah. RDBMS umum dirancang untuk *online transaction processing* (OLTP), yaitu transaksi kecil dalam jumlah besar, misalnya `INSERT` satu nilai mahasiswa. Sebaliknya, DW melayani *online analytical processing* (OLAP), yaitu kueri yang jumlahnya sedikit tetapi berat, misalnya `AVG(nilai_akhir)` atas seluruh nilai selama sepuluh semester.

| Aspek | RDBMS umum (PostgreSQL, MySQL) | *Cloud* DW (BigQuery, Snowflake, Redshift) |
| --- | --- | --- |
| Fokus rancangan | Transaksi dan kueri umum | Kueri analitik |
| Cara penyimpanan | Umumnya per baris (*row-oriented*) | Umumnya per kolom (*columnar*) |
| Kueri analitik besar | Memerlukan penyesuaian (*tuning*) manual | Telah dioptimalkan untuk kueri analitik |
| Penskalaan | Bergantung pada kapasitas server | Kapasitas komputasi dapat ditambah atau dikurangi sesuai beban |
| Pengelolaan infrastruktur | Oleh tim sendiri atau sebagian melalui *managed service* | Sebagian besar oleh penyedia *cloud* |

### Penyimpanan Berbasis Kolom

Misalkan tabel mahasiswa memiliki 20 kolom, sedangkan kueri hanya memerlukan kolom `prodi` dan `nilai_akhir`. Basis data berbasis baris membaca baris secara utuh, termasuk 18 kolom yang tidak digunakan. Basis data berbasis kolom menyimpan setiap kolom secara terpisah sehingga hanya kedua kolom tersebut yang dibaca.

```text
Row-oriented                           Columnar
[130124001, Andi, 0829.., IF, Aktif]   nim   : 130124001, 130124002
[130124002, Budi, 0897.., DS, Aktif]   nama  : Andi, Budi
                                       prodi : IF, DS   <- hanya kolom ini yang dibaca
```

Pada skema harga *on-demand*, BigQuery menghitung biaya kueri berdasarkan jumlah *byte* yang dipindai. Perintah `SELECT *` memindai seluruh kolom sehingga biayanya lebih tinggi daripada kueri yang hanya menyebutkan kolom yang diperlukan.

### Pemisahan Penyimpanan dan Komputasi

Pada server tradisional, media penyimpanan dan prosesor berada dalam satu mesin. Jika laporan akhir semester memerlukan daya komputasi yang lebih besar, server harus diganti dengan kapasitas yang lebih besar, termasuk media penyimpanannya. Pada *cloud* DW modern, kapasitas penyimpanan dan kapasitas komputasi dapat diskalakan secara terpisah. Data dapat terus bertambah tanpa menambah kapasitas komputasi, dan kapasitas komputasi dapat ditingkatkan saat beban tinggi tanpa menambah penyimpanan.

### *Serverless* dan *Auto-Scaling*

Materi perkuliahan membedakan kedua istilah ini. *Serverless* berarti server dikelola oleh penyedia *cloud*, bukan oleh pengguna. *Auto-scaling* berarti kapasitas komputasi menyesuaikan diri dengan beban kerja secara otomatis. BigQuery memiliki kedua sifat tersebut.

### Perbandingan Platform

| Platform | Model pengelolaan | Skema biaya umum | Kesesuaian penggunaan |
| --- | --- | --- | --- |
| [Google BigQuery](https://cloud.google.com/bigquery/docs/introduction) | *Serverless* | Per *byte* yang dipindai (*on-demand*) atau kapasitas *slot* | Tim yang tidak ingin mengelola klaster; tersedia Sandbox tanpa biaya untuk belajar |
| [Snowflake](https://docs.snowflake.com/en/user-guide/intro-key-concepts) | *Virtual warehouse* yang dapat diaktifkan dan dinonaktifkan | Kredit komputasi per detik ditambah biaya penyimpanan | Organisasi yang menggunakan lebih dari satu penyedia *cloud* (AWS, Azure, Google Cloud) |
| [Amazon Redshift](https://docs.aws.amazon.com/redshift/latest/mgmt/welcome.html) | *Provisioned cluster* atau Redshift Serverless | Per jam per *node*, atau per pemakaian (Serverless) | Organisasi yang sudah menggunakan AWS |

### Struktur Data di BigQuery

BigQuery mengatur data dalam tiga tingkat: *project* (wadah sumber daya Google Cloud), *dataset* (kelompok tabel), dan *table*. Dalam studi kasus ini, strukturnya adalah `dw-akademik` → `akademik_dw` → `fact_nilai`, `dim_mahasiswa`, dan tabel lainnya.

BigQuery tidak menegakkan *primary key* dan *foreign key*. Batasan tersebut dapat dideklarasikan, tetapi data yang melanggarnya tetap dimuat. Oleh karena itu, pemeriksaan relasi antara tabel fakta dan tabel dimensi menjadi tanggung jawab *pipeline*. Contoh pemeriksaannya dibahas pada bagian validasi *data mart*.

*Cloud* DW tepat digunakan apabila volume data terus bertambah, kueri analitiknya berat, banyak pengguna mengakses data secara bersamaan, dan tim tidak ingin mengelola server. Untuk data berukuran kecil yang jarang berubah, PostgreSQL sudah memadai.

## ETL dan ELT

*Data pipeline* adalah rangkaian proses yang memindahkan data dari sistem sumber ke sistem tujuan secara terstruktur dan dapat diulang. Dua pola yang umum digunakan adalah ETL (*extract, transform, load*) dan ELT (*extract, load, transform*). Perbedaan keduanya terletak pada urutan proses, yaitu kapan dan di mana data dibersihkan.

### *Extract*

Proses *extract* dimulai dari kebutuhan DW dan pemetaan sumber ke target (*source-to-target mapping*), bukan dari penyalinan seluruh tabel sumber. Materi perkuliahan menyebutkan enam keputusan yang perlu diambil sebelum kueri *extract* ditulis.

| Keputusan | Contoh dalam kasus perguruan tinggi |
| --- | --- |
| Sumber data | Basis data SIAKAD, API LMS, berkas CSV keuangan |
| Data yang diambil | Hanya kolom dan periode yang dibutuhkan |
| Cara pengambilan | Kueri basis data, permintaan API, pembacaan berkas, *snapshot*, atau CDC |
| Volume data | *Full extract* pada awal, kemudian hanya data baru atau data yang berubah |
| Jadwal | Setiap malam, setiap jam, atau sesuai ketersediaan sumber |
| Keamanan proses | Hak akses, beban pada server sumber, serta log waktu dan status *extract* |

Teknik untuk mengambil data yang berubah saja disebut *change data capture* (CDC). Materi perkuliahan membahas empat teknik CDC berikut.

| Teknik | Cara kerja | Kekurangan |
| --- | --- | --- |
| *Timestamp-based* | Mengambil baris yang nilai `updated_at`-nya lebih baru daripada waktu *extract* terakhir | Baris yang dihapus tidak terdeteksi |
| *Trigger-based* | *Trigger* pada basis data sumber mencatat setiap INSERT, UPDATE, dan DELETE ke tabel log | Menambah beban pada sistem operasional |
| *Log-based* | Membaca *transaction log* basis data yang semula digunakan untuk pencadangan dan pemulihan | Lebih rumit disiapkan |
| *Application-assisted* | Aplikasi sumber mengirimkan sendiri perubahan datanya | Bergantung pada aplikasi sumber |

### *Staging Area*

Hasil *extract* disimpan terlebih dahulu di *staging area* sebelum diolah. Dengan cara ini, proses *extract* dapat diulang tanpa membebani sistem sumber kembali, salinan data mentah tersedia untuk keperluan audit, dan transformasi dapat dijalankan terpisah dari jadwal *extract*.

### *Transform*

Transformasi menyeragamkan data yang berasal dari berbagai sumber. Materi perkuliahan menyusun tahapannya sebagai berikut: *profiling*, penyusunan aturan mutu data (*data quality rules*), pembersihan dan standardisasi, integrasi dan pemetaan, pemuatan, lalu validasi.

Berikut contoh tabel mahasiswa dari SIAKAD.

| nim | nama | kode\_prodi | status |
| --- | --- | --- | --- |
| 130124001 | ' Andi ' | IF | Aktif |
| 130124002 | Budi | DS | AKTIF |
| NULL | Citra | XX | Aktif |

*Profiling* pada tabel tersebut menemukan empat masalah: spasi berlebih pada nama, format status yang tidak seragam, NIM kosong, dan kode program studi yang tidak dikenal. Setiap temuan kemudian dirumuskan menjadi aturan yang dapat diuji.

| Temuan | Tindakan | Hasil |
| --- | --- | --- |
| Nama `' Andi '` mengandung spasi berlebih | *Trim* | `'Andi'` |
| `AKTIF` dan `Aktif` | Standardisasi | `Aktif` |
| NIM kosong | Tolak atau karantina | Tidak dimuat dan dicatat di tabel kesalahan |
| Kode program studi `XX` tidak dikenal | Validasi dan beri tanda | Diperiksa secara manual |
| Kode `IF` dan `DS` | Pemetaan ke tabel referensi | `Informatika` dan `Data Science` |

Dua baris dengan NIM yang sama belum tentu merupakan duplikat karena keduanya dapat mencatat riwayat perubahan status yang sah. Oleh karena itu, deduplikasi dan pengisian nilai kosong baru dilakukan setelah aturan bisnisnya jelas.

### *Load*

*Full load* mengosongkan tabel target, lalu mengisinya kembali secara keseluruhan. Cara ini sederhana dan sesuai untuk tabel dimensi kecil seperti `dim_prodi`. *Incremental load* hanya memuat baris baru atau baris yang berubah sehingga digunakan untuk tabel fakta seperti `fact_nilai` yang bertambah setiap semester.

### Pemilihan antara ETL dan ELT

Pada ETL, data dibersihkan di server atau perangkat ETL yang terpisah sebelum dimuat ke DW. Pada ELT, data mentah dimuat terlebih dahulu ke DW, kemudian dibersihkan dengan SQL di dalam DW.

| Aspek | ETL | ELT |
| --- | --- | --- |
| Urutan | *Extract* → *Transform* → *Load* | *Extract* → *Load* → *Transform* |
| Tempat transformasi | Server atau perangkat ETL terpisah (misalnya Informatica, SSIS, atau Pentaho) | Di dalam DW dengan SQL |
| Data mentah di DW | Tidak ada; hanya data bersih | Ada, di *raw table* atau *staging table* |
| Jika aturan transformasi berubah | *Extract* ulang dari sumber | Jalankan ulang SQL terhadap data mentah |
| Kesesuaian penggunaan | DW *on-premise* atau data sensitif yang harus dibersihkan atau disamarkan sebelum dimuat | *Cloud* DW dengan kapasitas komputasi yang dapat diskalakan |

![Diagram ETL vs ELT: posisi tahap transform](gambar/diagram-etl-vs-elt.png)

Kotak berwarna pada diagram menandai tahap *transform*.

ELT banyak digunakan pada *cloud* DW karena kapasitas komputasinya dapat diskalakan sehingga transformasi dapat dijalankan di tempat data disimpan. Jika aturan transformasi berubah, SQL cukup dijalankan ulang terhadap data mentah yang sudah tersedia di DW. Salah satu perangkat yang dirancang untuk tahap ini adalah dbt, yang mentransformasikan data mentah langsung di platform data *cloud* ([dbt Labs, n.d.](https://docs.getdbt.com/docs/introduction)).

### Contoh ELT di BigQuery

Langkah pertama adalah memuat data mentah dari SIAKAD apa adanya ke tabel `raw_mahasiswa` melalui *batch load* berkas CSV.

Langkah kedua adalah menjalankan pembersihan dan standardisasi dengan SQL di BigQuery.

```sql
CREATE OR REPLACE TABLE akademik_dw.stg_mahasiswa AS
SELECT
  TRIM(r.nim)                              AS nim,
  INITCAP(TRIM(r.nama))                    AS nama,
  COALESCE(p.nama_prodi, 'Tidak Dikenal')  AS prodi,
  INITCAP(TRIM(r.status))                  AS status   -- 'AKTIF' menjadi 'Aktif'
FROM akademik_dw.raw_mahasiswa r
LEFT JOIN akademik_dw.ref_prodi p
  ON UPPER(TRIM(r.kode_prodi)) = p.kode_prodi
WHERE r.nim IS NOT NULL;                   -- baris tanpa NIM tidak dimuat
```

Langkah ketiga adalah menyimpan baris yang ditolak di tabel karantina agar dapat ditelusuri dan diperbaiki.

```sql
CREATE OR REPLACE TABLE akademik_dw.err_mahasiswa AS
SELECT *, 'NIM kosong' AS alasan, CURRENT_TIMESTAMP() AS dicatat_pada
FROM akademik_dw.raw_mahasiswa
WHERE nim IS NULL;
```

### Pemantauan *Pipeline*

Materi perkuliahan menyebutkan tiga syarat *pipeline* yang baik, yaitu *reliable*, *observable*, dan *recoverable*. Status, durasi, dan jumlah baris setiap eksekusi dicatat. Hasilnya divalidasi dari segi kelengkapan dan integritas. Kesalahan disimpan dalam log sehingga eksekusi yang gagal dapat diperbaiki dan dijalankan ulang. Tanpa pencatatan tersebut, kegagalan *pipeline* tidak terdeteksi dan dasbor tetap menampilkan data lama.

## *Physical Design* dan Implementasi

*Logical design* menentukan struktur dan makna data, misalnya *star schema* yang terdiri atas satu tabel fakta dan beberapa tabel dimensi. *Physical design* menentukan cara struktur tersebut diwujudkan pada platform tertentu, termasuk tipe data, cara tabel dipartisi, serta hasil yang disimpan atau dihitung ulang. *Star schema* yang sama dapat diimplementasikan secara berbeda di PostgreSQL dan di BigQuery.

### Model Logis

Proses bisnis dalam studi kasus ini adalah penilaian mata kuliah. *Grain* tabel faktanya ditetapkan sebagai berikut: satu baris berisi nilai akhir satu mahasiswa untuk satu mata kuliah pada satu semester.

*Grain* menentukan ukuran (*measure*) yang boleh disimpan. Kolom `anggaran_prodi_tahunan`, misalnya, tidak boleh dimasukkan ke tabel ini karena nilainya akan berulang pada setiap baris mahasiswa dan terjumlah berkali-kali ketika dihitung dengan `SUM` (Kimball & Ross, 2013).

Tabel `fact_nilai` terhubung ke empat tabel dimensi, yaitu `dim_mahasiswa`, `dim_mata_kuliah`, `dim_prodi`, dan `dim_semester`.

![Star schema DW akademik: fact_nilai dengan empat dimensi](gambar/diagram-star-schema.png)

Tabel fakta menyimpan angka dan *foreign key*, sedangkan tabel dimensi menyimpan atribut untuk menyaring dan mengelompokkan angka tersebut.

### Kunci dan Tipe Data

NIM merupakan kunci alami (*natural key*) dari sistem sumber. DW menggunakan kunci pengganti (*surrogate key*), yaitu `mahasiswa_key`, berupa nomor yang dibuat oleh DW sendiri. Kebutuhan akan kunci pengganti terlihat ketika mahasiswa pindah program studi: DW perlu menyimpan dua versi baris untuk mahasiswa yang sama, padahal kedua versi tersebut memiliki NIM yang sama.

Cara menyimpan riwayat seperti ini disebut *slowly changing dimension* (SCD) Tipe 2. Baris lama diberi tanggal akhir berlaku, kemudian baris baru ditambahkan (Kimball & Ross, 2013).

| mahasiswa\_key | nim | nama | prodi | berlaku\_mulai | berlaku\_sampai | is\_current |
| --- | --- | --- | --- | --- | --- | --- |
| 101 | 130124001 | Andi | Informatika | 2024-08-01 | 2025-07-31 | FALSE |
| 245 | 130124001 | Andi | Data Science | 2025-08-01 | 9999-12-31 | TRUE |

Dengan struktur tersebut, nilai Andi sebelum Agustus 2025 tetap tercatat pada Program Studi Informatika, sedangkan nilai setelahnya tercatat pada Program Studi Data Science. Laporan tahun akademik sebelumnya tidak berubah karena perpindahan tersebut.

Untuk tipe data, kolom kunci menggunakan `INT64`, kolom tanggal menggunakan `DATE` (bukan `STRING`), dan kolom nilai menggunakan `NUMERIC`. Tanggal yang disimpan sebagai *string* tidak dapat dijadikan kolom partisi.

### *Partitioning* dan *Clustering*

BigQuery tidak menggunakan indeks B-*tree* seperti RDBMS. Untuk mengurangi jumlah data yang dipindai, BigQuery menyediakan *partitioning* dan *clustering* (Google Cloud, n.d.-a, n.d.-c).

| Aspek | *Partitioning* | *Clustering* |
| --- | --- | --- |
| Cara kerja | Membagi tabel berdasarkan satu kolom, biasanya tanggal | Mengurutkan data dalam blok penyimpanan berdasarkan paling banyak empat kolom |
| Mekanisme | *Partition pruning*: partisi yang tidak sesuai dengan filter dilewati | *Block pruning*: blok yang tidak relevan dilewati |
| Contoh kolom | `tanggal_nilai` | `prodi_key`, `mahasiswa_key` |
| Paling bermanfaat jika | Kueri menyaring rentang tanggal | Kueri menyaring atau mengelompokkan kolom tertentu |
| Hal yang perlu diperhatikan | Partisi kecil yang terlalu banyak menambah beban metadata | Urutan kolom berpengaruh; manfaatnya kecil pada tabel kecil |

Kolom partisi dan kolom *clustering* dipilih berdasarkan pola kueri. Studi kasus ini mengasumsikan bahwa dasbor akademik paling sering menyaring data berdasarkan tanggal dan program studi. Oleh karena itu, `fact_nilai` dipartisi per bulan berdasarkan `tanggal_nilai` dan dikelompokkan berdasarkan `prodi_key` dan `mahasiswa_key`.

```sql
CREATE OR REPLACE TABLE akademik_dw.fact_nilai (
  mahasiswa_key    INT64   NOT NULL,
  mata_kuliah_key  INT64   NOT NULL,
  prodi_key        INT64   NOT NULL,
  semester_key     INT64   NOT NULL,  -- contoh: 20251 = Ganjil 2025/2026
  tanggal_nilai    DATE    NOT NULL,
  nilai_akhir      NUMERIC,           -- skala 0-100
  sks              INT64,
  bobot_x_sks      NUMERIC            -- komponen untuk menghitung IPK
)
PARTITION BY DATE_TRUNC(tanggal_nilai, MONTH)
CLUSTER BY prodi_key, mahasiswa_key;
```

Kolom `bobot_x_sks` diperlukan karena IPK merupakan ukuran yang tidak aditif (*non-additive*). Rata-rata IPK setiap mahasiswa tidak sama dengan IPK gabungan. Oleh karena itu, yang disimpan adalah komponennya, yaitu `bobot × sks` dan `sks`. IPK kemudian dihitung dengan `SUM(bobot_x_sks) / SUM(sks)` pada tingkat agregasi apa pun.

Pengisian tabel fakta dilakukan dengan mencari kunci pengganti dari setiap tabel dimensi (*lookup*).

```sql
INSERT INTO akademik_dw.fact_nilai
SELECT
  m.mahasiswa_key, mk.mata_kuliah_key, p.prodi_key, s.semester_key,
  n.tanggal_nilai, n.nilai_akhir, mk.sks, n.bobot * mk.sks
FROM akademik_dw.stg_nilai n
JOIN akademik_dw.dim_mahasiswa   m  ON n.nim = m.nim
  AND n.tanggal_nilai BETWEEN m.berlaku_mulai AND m.berlaku_sampai  -- versi SCD yang berlaku
JOIN akademik_dw.dim_prodi       p  ON m.prodi = p.nama_prodi      -- prodi sesuai versi SCD
JOIN akademik_dw.dim_mata_kuliah mk ON n.kode_mk = mk.kode_mk
JOIN akademik_dw.dim_semester    s  ON n.kode_semester = s.kode_semester;
```

BigQuery Sandbox tidak mendukung perintah DML seperti `INSERT` (Google Cloud, n.d.-d). Pada Sandbox, gunakan `CREATE OR REPLACE TABLE ... AS SELECT` sebagai gantinya.

### Penyimpanan Hasil atau Perhitungan saat Kueri

Hasil analisis dapat ditempatkan pada empat jenis struktur berikut.

| Struktur | Menyimpan data | Selalu mutakhir | Kegunaan |
| --- | --- | --- | --- |
| *Base table* (`fact_nilai`) | Ya, data terperinci | Mengikuti jadwal pemuatan | Data inti pada *grain* terkecil |
| *Logical view* (`v_rata_nilai_prodi`) | Tidak, hanya definisi SQL | Ya, dihitung saat diakses | Rumus yang digunakan di banyak laporan |
| *Summary table* (`summary_nilai_prodi`) | Ya, hasil agregasi | Mengikuti jadwal pembaruan | Agregasi berat yang dibaca berulang kali |
| *Materialized view* (`mv_rata_nilai_prodi`) | Ya, dikelola BigQuery | Diperbarui oleh BigQuery | Agregasi berulang dengan pola SQL yang didukung |

Contoh berikut membuat *view* agar rumus rata-rata nilai program studi cukup ditulis sekali dan dapat digunakan oleh semua dasbor.

```sql
CREATE OR REPLACE VIEW akademik_dw.v_rata_nilai_prodi AS
SELECT p.nama_prodi, s.tahun_akademik, s.semester,
       AVG(f.nilai_akhir)              AS rata_nilai,
       COUNT(DISTINCT f.mahasiswa_key) AS jumlah_mahasiswa
FROM akademik_dw.fact_nilai f
JOIN akademik_dw.dim_prodi    p USING (prodi_key)
JOIN akademik_dw.dim_semester s USING (semester_key)
GROUP BY 1, 2, 3;
```

Struktur yang menyimpan hasil, seperti *summary table* dan *materialized view*, memerlukan ruang penyimpanan dan pembaruan berkala, tetapi cepat dibaca. Sebaliknya, *view* tidak memerlukan ruang penyimpanan dan selalu mengikuti data terbaru, tetapi kueri sumbernya dijalankan setiap kali *view* diakses.

### Strategi Pembaruan Hasil Agregasi

Ketika data pada tabel sumber berubah, hasil agregasi yang tersimpan perlu diperbarui agar tetap sesuai dengan data terbaru. Materi perkuliahan membedakan tiga strategi pembaruan (*refresh*) berdasarkan cara, waktu, dan jumlah data yang diproses ulang.

| Strategi | Cara kerja | Contoh dalam studi kasus |
| --- | --- | --- |
| *Full refresh* | Menghitung ulang seluruh hasil agregasi dari tabel sumber, lalu mengganti hasil yang tersimpan | Membangun ulang `summary_nilai_prodi` setiap akhir semester |
| *Incremental refresh* | Memproses hanya perubahan data yang relevan tanpa menghitung ulang seluruh data jika memungkinkan | Memperbarui agregasi semester yang menerima nilai mahasiswa baru |
| *Automated refresh* | Menjalankan pembaruan secara otomatis melalui jadwal atau mekanisme yang dikelola basis data | *Scheduled query* BigQuery, atau pembaruan otomatis pada *materialized view* |

*Full refresh* paling sederhana dan cocok untuk tabel ringkasan kecil. *Incremental refresh* lebih hemat ketika data historis jarang berubah dan hanya semester berjalan yang bertambah. *Automated refresh* mengurangi risiko lupa menjalankan pembaruan, yang dapat membuat dasbor menampilkan data lama.

### Pengukuran Hasil Optimasi

BigQuery menampilkan *bytes processed* (dasar perhitungan biaya *on-demand*), *execution time*, dan *slot time* pada tab *Execution details*. Untuk membandingkan kueri sebelum dan sesudah optimasi, kedua kueri dijalankan pada data yang sama dengan *query cache* dinonaktifkan, kemudian hasilnya dipastikan identik.

```sql
-- Memindai seluruh tabel: SELECT * tanpa filter partisi
SELECT * FROM akademik_dw.fact_nilai;

-- Memindai lebih sedikit: kolom tertentu, filter partisi, dan filter cluster
SELECT mahasiswa_key, nilai_akhir
FROM akademik_dw.fact_nilai
WHERE tanggal_nilai >= '2026-01-01' AND tanggal_nilai < '2027-01-01'
  AND prodi_key = 10;
```

Kueri yang lebih cepat belum tentu lebih murah. *Execution time* mengukur kecepatan, sedangkan biaya *on-demand* ditentukan oleh *bytes processed*.

## *Data Mart*

Bagian akademik, keuangan, dan kemahasiswaan menggunakan DW yang sama, tetapi masing-masing hanya memerlukan sebagian datanya. *Data mart* adalah struktur penyajian data dengan cakupan yang lebih sempit, yaitu satu *subject area*, satu proses bisnis, atau satu kelompok pengguna.

| *Data mart* | Pengguna | Contoh analisis |
| --- | --- | --- |
| Akademik | Bagian akademik dan kaprodi | Rata-rata nilai, tingkat kelulusan, kinerja program studi |
| Kemahasiswaan | Bagian kemahasiswaan | Penerima beasiswa, penyaluran dana, status mahasiswa |
| Keuangan | Bagian keuangan | Pembayaran UKT, tunggakan, pendapatan |
| Penerimaan | Panitia PMB | Jumlah pendaftar, tingkat penerimaan, tren registrasi |

Materi perkuliahan menyebutkan empat manfaat *data mart*: memudahkan pengguna memakai data, menjaga konsistensi definisi KPI, meningkatkan efisiensi kueri yang sering dijalankan, dan membatasi akses. Bagian keuangan, misalnya, tidak perlu melihat nilai mahasiswa.

### *Dependent*, *Independent*, dan *Hybrid*

| Aspek | *Dependent* | *Independent* | *Hybrid* |
| --- | --- | --- | --- |
| Sumber data | *Data warehouse* | Langsung dari sistem sumber | DW dan sumber lain |
| Ketergantungan pada DW | Ya | Tidak | Sebagian |
| Konsistensi | Mengikuti standardisasi DW | Bergantung pada pengelolaan setiap *mart* | Memerlukan penyelarasan antarsumber |
| Risiko | Mutunya bergantung pada DW | *Data silo* dan redundansi | Integrasi lebih rumit |

*Independent data mart* lebih cepat dibangun karena tidak perlu menunggu DW selesai. Risikonya, setiap *mart* dapat memiliki definisi sendiri. Jika *mart* akademik dan *mart* kemahasiswaan menghitung mahasiswa aktif dengan aturan yang berbeda, dua laporan dalam rapat yang sama akan menampilkan jumlah yang berbeda.

### Pendekatan Kimball dan Inmon

Inmon dan Kimball mengusulkan urutan pembangunan yang berbeda. Inmon (2005) menggunakan pendekatan *top-down*: *enterprise data warehouse* yang ternormalisasi (3NF) dibangun lebih dahulu, kemudian *data mart* dimensional diturunkan darinya. Dalam pendekatan ini, *data mart* selalu bersifat *dependent*.

Kimball dan Ross (2013) menggunakan pendekatan *bottom-up*: *data mart* dimensional dibangun satu per satu untuk setiap proses bisnis. *Data mart* tersebut disatukan oleh *conformed dimension*, yaitu dimensi yang identik dan digunakan di beberapa *mart*, seperti `dim_mahasiswa`, `dim_semester`, dan `dim_prodi`. Kumpulan *data mart* yang saling terhubung itu membentuk DW.

Kimball merencanakan *conformed dimension* dengan *enterprise bus matrix* sebagai berikut.

| Proses bisnis | dim\_mahasiswa | dim\_semester | dim\_prodi | dim\_mata\_kuliah | dim\_beasiswa |
| --- | --- | --- | --- | --- | --- |
| Penilaian (fact\_nilai) | ✓ | ✓ | ✓ | ✓ |  |
| Penyaluran beasiswa (fact\_beasiswa) | ✓ | ✓ | ✓ |  | ✓ |
| Pembayaran UKT (fact\_pembayaran) | ✓ | ✓ | ✓ |  |  |

Dimensi yang dicentang pada beberapa baris, seperti `dim_mahasiswa` dan `dim_semester`, digunakan bersama oleh beberapa proses bisnis. Dimensi bersama inilah yang memungkinkan pertanyaan tentang nilai dan beasiswa pada awal artikel dijawab melalui *drill-across*.

### Kapan *Data Mart* Tambahan Diperlukan

Pembuatan *data mart* tambahan merupakan keputusan desain, bukan tahap wajib dalam setiap arsitektur DW. Materi perkuliahan memberikan panduan berikut.

| Kondisi | *Data mart* tambahan |
| --- | --- |
| Struktur fakta dan dimensi yang ada sudah memenuhi kebutuhan BI | Tidak diperlukan |
| BI membutuhkan *grain* yang berbeda | Dapat dipertimbangkan |
| Analisis melibatkan beberapa proses bisnis dengan pengolahan yang kompleks | Dapat dipertimbangkan |
| Perhitungan dan transformasi yang sama dilakukan berulang kali | Dapat dipertimbangkan |
| Kueri analitik tertentu perlu dioptimalkan | Dapat dipertimbangkan |
| Data perlu disajikan dengan cakupan dan hak akses khusus | Dapat dipertimbangkan |

Dalam studi kasus ini, dasbor kinerja akademik membutuhkan *grain* per program studi per semester, berbeda dari *grain* `fact_nilai` yang per mahasiswa per mata kuliah. Dasbor itu juga dibuka berulang kali dengan perhitungan yang sama. Kedua kondisi tersebut menjadi alasan untuk membuat *data mart* akademik yang dibahas pada bagian berikutnya.

### Penerjemahan Kebutuhan BI ke Desain

Desain *data mart* dimulai dari kebutuhan pengguna. Materi perkuliahan memberikan contoh kebutuhan berikut.

> Bagian akademik membutuhkan dashboard untuk memantau performa akademik mahasiswa berdasarkan program studi dan semester.

Kebutuhan tersebut diterjemahkan menjadi enam keputusan desain. Batas nilai lulus dan jadwal pembaruan di bawah ini merupakan asumsi studi kasus.

1. Cakupan: proses bisnis penilaian selama tiga tahun akademik terakhir.
2. Ukuran dan aturan bisnis: rata-rata nilai, jumlah mahasiswa, dan persentase kelulusan mata kuliah (nilai minimal 60).
3. Dimensi dan atribut: program studi dan semester. Nama mahasiswa tidak diperlukan untuk dasbor ini.
4. *Grain*: per program studi per semester. *Grain* ini membuat dasbor ringan, tetapi analisis tidak dapat ditelusuri (*drill-down*) sampai tingkat mahasiswa. Materi perkuliahan menegaskan bahwa *grain* ditentukan oleh kebutuhan BI, bukan semata-mata oleh pertimbangan kinerja kueri.
5. Pembaruan: sekali sehari.
6. Akses: hanya bagian akademik dan kaprodi.

### Strategi Implementasi

*Data mart* tidak harus berupa tabel fisik baru. Materi perkuliahan menyebutkan empat strategi implementasi, diurutkan dari yang paling ringan.

1. Menggunakan kembali `fact_nilai` dan tabel dimensinya apa adanya jika struktur tersebut sudah memenuhi kebutuhan BI.
2. *Logical view*, untuk memilih kolom, menyaring baris, dan merapikan struktur. Datanya selalu mutakhir dan tidak memerlukan ruang penyimpanan tambahan.
3. *Materialized view*, untuk agregasi yang dijalankan berulang dengan pola SQL yang didukung BigQuery. Pembaruannya dikelola oleh BigQuery (Google Cloud, n.d.-b).
4. *Physical table*, untuk transformasi kompleks seperti penggabungan beberapa proses bisnis. Strategi ini memerlukan *pipeline* pembaruan tersendiri.

Dasbor kinerja akademik menjalankan agregasi sederhana yang sama secara berulang. Oleh karena itu, *materialized view* sesuai untuk kebutuhan ini.

```sql
CREATE MATERIALIZED VIEW akademik_dw.mart_akademik_prodi_semester AS
SELECT
  prodi_key,
  semester_key,
  AVG(nilai_akhir)            AS rata_nilai,
  COUNT(*)                    AS jumlah_nilai,
  COUNTIF(nilai_akhir >= 60)  AS jumlah_lulus_mk,
  SUM(bobot_x_sks)            AS total_bobot_x_sks,
  SUM(sks)                    AS total_sks
FROM akademik_dw.fact_nilai
GROUP BY prodi_key, semester_key;
```

*Data mart* ini menyimpan `jumlah_lulus_mk` dan `jumlah_nilai`, bukan persentase kelulusan. *Data mart* ini juga menyimpan `total_bobot_x_sks` dan `total_sks`, bukan IPK. Rasio dihitung di dasbor agar tetap benar ketika beberapa semester atau program studi digabungkan.

### *Drill-Across* Nilai dan Beasiswa

Dua tabel fakta digabungkan melalui *conformed dimension*. Setiap tabel fakta diagregasi terlebih dahulu ke tingkat yang sama, yaitu mahasiswa per semester, kemudian keduanya digabungkan dengan JOIN.

```sql
WITH nilai AS (
  SELECT mahasiswa_key, semester_key, AVG(nilai_akhir) AS rata_nilai
  FROM akademik_dw.fact_nilai
  GROUP BY 1, 2
),
beasiswa AS (
  SELECT DISTINCT mahasiswa_key, semester_key, TRUE AS penerima
  FROM akademik_dw.fact_beasiswa
)
SELECT
  s.tahun_akademik,
  IFNULL(b.penerima, FALSE)        AS penerima_beasiswa,
  ROUND(AVG(n.rata_nilai), 2)      AS rata_nilai,
  COUNT(DISTINCT n.mahasiswa_key)  AS jumlah_mahasiswa
FROM nilai n
LEFT JOIN beasiswa b USING (mahasiswa_key, semester_key)
JOIN akademik_dw.dim_semester s USING (semester_key)
GROUP BY 1, 2
ORDER BY 1, 2;
```

Jika `fact_nilai` langsung digabungkan dengan `fact_beasiswa` pada tingkat baris, mahasiswa yang menerima dua beasiswa akan terhitung dua kali pada setiap nilainya (*double counting*).

### Validasi dan Rekonsiliasi

Sebelum *data mart* diserahkan kepada tim BI, angka di dalamnya dicocokkan dengan DW. Berikut tiga pemeriksaan dasarnya.

```sql
-- 1. Rekonsiliasi: jumlah baris di mart sama dengan di DW
SELECT
  (SELECT COUNT(*) FROM akademik_dw.fact_nilai)                            AS baris_dw,
  (SELECT SUM(jumlah_nilai) FROM akademik_dw.mart_akademik_prodi_semester) AS baris_mart;

-- 2. Integritas: fakta yang tidak memiliki pasangan di dimensi (orphan)
SELECT COUNT(*) AS orphan
FROM akademik_dw.fact_nilai f
LEFT JOIN akademik_dw.dim_prodi p USING (prodi_key)
WHERE p.prodi_key IS NULL;

-- 3. Grain: tidak ada duplikat pada grain yang telah ditetapkan
SELECT mahasiswa_key, mata_kuliah_key, semester_key, COUNT(*) AS n
FROM akademik_dw.fact_nilai
GROUP BY 1, 2, 3
HAVING COUNT(*) > 1;
```

Karena BigQuery tidak menegakkan *foreign key*, pemeriksaan kedua merupakan satu-satunya pemeriksaan yang dapat menemukan baris fakta tanpa pasangan dimensi.

| Masalah | Penyebab umum | Dampak |
| --- | --- | --- |
| Baris hilang | Filter atau INNER JOIN yang keliru | Data tidak lengkap |
| Baris ganda | JOIN antartabel fakta atau *grain* yang tidak tepat | KPI menggelembung (*double counting*) |
| Agregasi keliru | Merata-ratakan nilai rata-rata atau persentase | KPI tidak akurat |
| Aturan bisnis berbeda | Rumus KPI ditulis ulang pada setiap laporan | Angka berbeda antardasbor |
| Data kedaluwarsa | Pembaruan gagal tanpa terdeteksi | Dasbor menampilkan kondisi lama |

### Dokumentasi untuk Tim BI

Tim BI memerlukan dokumentasi agar tidak perlu menebak arti data. Dokumentasi tersebut mencakup struktur dan *grain* tabel, kamus data (*data dictionary*), alur data (*data lineage*) dari SIAKAD sampai dasbor, rumus KPI, jadwal pembaruan, hak akses, dan keterbatasan data yang sudah diketahui.

## Mencoba Contoh SQL

Seluruh SQL dalam artikel ini dapat dijalankan di BigQuery Sandbox dengan akun Google tanpa kartu kredit atau akun penagihan (Google Cloud, n.d.-d). Karena Sandbox tidak mendukung DML (`INSERT` dan `UPDATE`), ganti `INSERT INTO` dengan `CREATE OR REPLACE TABLE ... AS SELECT`.

Script uji lengkap beserta data contoh dan hasil yang diharapkan tersedia di [`sql/uji_artikel_dw_bigquery.sql`](sql/uji_artikel_dw_bigquery.sql).

## Referensi

Amazon Web Services. (n.d.). *What is Amazon Redshift?* Amazon Redshift Management Guide. https://docs.aws.amazon.com/redshift/latest/mgmt/welcome.html

dbt Labs. (n.d.). *What is dbt?* dbt Developer Hub. https://docs.getdbt.com/docs/introduction

Google Cloud. (n.d.-a). *Introduction to clustered tables*. BigQuery Documentation. https://docs.cloud.google.com/bigquery/docs/clustered-tables

Google Cloud. (n.d.-b). *Introduction to materialized views*. BigQuery Documentation. https://docs.cloud.google.com/bigquery/docs/materialized-views-intro

Google Cloud. (n.d.-c). *Introduction to partitioned tables*. BigQuery Documentation. https://docs.cloud.google.com/bigquery/docs/partitioned-tables

Google Cloud. (n.d.-d). *Try BigQuery using the sandbox*. BigQuery Documentation. https://docs.cloud.google.com/bigquery/docs/sandbox

Inmon, W. H. (2005). *Building the data warehouse* (4th ed.). John Wiley & Sons.

Kimball, R., & Ross, M. (2013). *The data warehouse toolkit: The definitive guide to dimensional modeling* (3rd ed.). John Wiley & Sons.

Program Studi Data Warehouse (CDK4LBY3), Fakultas Informatika. (2026). *Cloud data warehouse & ETL/ELT introduction; Physical design & data warehouse implementation; Data mart development untuk BI; ETL process & query* \[Materi perkuliahan\].

Snowflake. (n.d.). *Snowflake key concepts and architecture*. Snowflake Documentation. https://docs.snowflake.com/en/user-guide/intro-key-concepts

### Bacaan Lanjutan dari Materi Perkuliahan

Buku berikut tercantum dalam daftar pustaka materi perkuliahan, tetapi tidak dikutip langsung dalam artikel ini.

Golfarelli, M., & Rizzi, S. (2009). *Data warehouse design: Modern principles and methodologies*. McGraw-Hill.

Kimball Group. (n.d.). *Dimensional modeling techniques*. https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/

Kimball, R., Ross, M., Thornthwaite, W., Mundy, J., & Becker, B. (2008). *The data warehouse lifecycle toolkit* (2nd ed.). John Wiley & Sons.

Pratama, I. P. A. E. (2017). *Handbook data warehouse*. Informatika Bandung.

Rainardi, V. (2008). *Building a data warehouse: With examples in SQL Server*. Apress.

Taniar, D., & Rahayu, W. (2021). *Data warehousing and analytics: Fueling the data engine*. Springer.
