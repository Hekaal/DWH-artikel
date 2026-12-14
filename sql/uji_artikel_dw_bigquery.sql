-- =====================================================================
-- Uji SQL artikel "Membangun Data Warehouse Akademik di BigQuery"
-- Jalankan di BigQuery Sandbox: https://console.cloud.google.com/bigquery
--
-- Catatan Sandbox:
-- 1. Sandbox tidak mendukung DML (INSERT/UPDATE), jadi semua pengisian
--    tabel memakai CREATE OR REPLACE TABLE ... AS SELECT.
-- 2. Tabel dan partisi di Sandbox kedaluwarsa setelah 60 hari. Karena itu
--    tanggal_nilai pada data contoh dibuat November-Desember 2026. Kalau
--    tanggalnya lebih dari 60 hari yang lalu, partisinya langsung hilang
--    dan tabel fakta akan terlihat kosong.
-- 3. Jalankan blok satu per satu (sorot blok, lalu klik Run), atau
--    jalankan semuanya sekaligus sebagai script.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. Dataset
-- ---------------------------------------------------------------------
CREATE SCHEMA IF NOT EXISTS akademik_dw;

-- ---------------------------------------------------------------------
-- 1. Data contoh (sistem sumber dan dimensi)
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE akademik_dw.raw_mahasiswa AS
SELECT * FROM UNNEST([
  STRUCT('130124001' AS nim, ' Andi ' AS nama, 'IF' AS kode_prodi, 'Aktif' AS status),
  STRUCT('130124002', 'Budi', 'DS', 'AKTIF'),
  STRUCT(CAST(NULL AS STRING), 'Citra', 'XX', 'Aktif')
]);

CREATE OR REPLACE TABLE akademik_dw.ref_prodi AS
SELECT * FROM UNNEST([
  STRUCT('IF' AS kode_prodi, 'Informatika' AS nama_prodi),
  STRUCT('DS', 'Data Science')
]);

-- dim_mahasiswa dengan SCD Type 2: Andi pindah dari Informatika ke
-- Data Science per 1 Desember 2026 (tanggal contoh).
CREATE OR REPLACE TABLE akademik_dw.dim_mahasiswa AS
SELECT * FROM UNNEST([
  STRUCT(101 AS mahasiswa_key, '130124001' AS nim, 'Andi' AS nama, 'Informatika' AS prodi,
         DATE '2024-08-01' AS berlaku_mulai, DATE '2026-11-30' AS berlaku_sampai, FALSE AS is_current),
  STRUCT(245, '130124001', 'Andi', 'Data Science', DATE '2026-12-01', DATE '9999-12-31', TRUE),
  STRUCT(102, '130124002', 'Budi', 'Data Science', DATE '2024-08-01', DATE '9999-12-31', TRUE)
]);

CREATE OR REPLACE TABLE akademik_dw.dim_prodi AS
SELECT * FROM UNNEST([
  STRUCT(10 AS prodi_key, 'IF' AS kode_prodi, 'Informatika' AS nama_prodi, 'Informatika' AS fakultas),
  STRUCT(20, 'DS', 'Data Science', 'Informatika')
]);

CREATE OR REPLACE TABLE akademik_dw.dim_semester AS
SELECT * FROM UNNEST([
  STRUCT(20261 AS semester_key, '2026/2027' AS tahun_akademik, 'Ganjil' AS semester, '2026-1' AS kode_semester)
]);

CREATE OR REPLACE TABLE akademik_dw.dim_mata_kuliah AS
SELECT * FROM UNNEST([
  STRUCT(1 AS mata_kuliah_key, 'DW01' AS kode_mk, 'Data Warehouse' AS nama_mk, 3 AS sks),
  STRUCT(2, 'BD01', 'Basis Data', 4)
]);

CREATE OR REPLACE TABLE akademik_dw.stg_nilai AS
SELECT * FROM UNNEST([
  STRUCT('130124001' AS nim, 'DW01' AS kode_mk, '2026-1' AS kode_semester,
         DATE '2026-11-20' AS tanggal_nilai, NUMERIC '85' AS nilai_akhir, NUMERIC '4' AS bobot),
  STRUCT('130124001', 'BD01', '2026-1', DATE '2026-12-05', NUMERIC '55', NUMERIC '1'),
  STRUCT('130124002', 'DW01', '2026-1', DATE '2026-11-20', NUMERIC '70', NUMERIC '3'),
  STRUCT('130124002', 'BD01', '2026-1', DATE '2026-12-05', NUMERIC '90', NUMERIC '4')
]);

-- Budi menerima dua beasiswa pada semester yang sama (untuk uji double counting).
CREATE OR REPLACE TABLE akademik_dw.fact_beasiswa AS
SELECT * FROM UNNEST([
  STRUCT(102 AS mahasiswa_key, 20261 AS semester_key, 1 AS beasiswa_key, NUMERIC '5000000' AS nominal),
  STRUCT(102, 20261, 2, NUMERIC '2000000')
]);

-- ---------------------------------------------------------------------
-- 2. ELT: cleansing dan karantina (sama dengan artikel)
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE akademik_dw.stg_mahasiswa AS
SELECT
  TRIM(r.nim)                              AS nim,
  INITCAP(TRIM(r.nama))                    AS nama,
  COALESCE(p.nama_prodi, 'Tidak Dikenal')  AS prodi,
  INITCAP(TRIM(r.status))                  AS status   -- 'AKTIF' menjadi 'Aktif'
FROM akademik_dw.raw_mahasiswa r
LEFT JOIN akademik_dw.ref_prodi p
  ON UPPER(TRIM(r.kode_prodi)) = p.kode_prodi
WHERE r.nim IS NOT NULL;
-- Harapan: 2 baris, Andi/Informatika/Aktif dan Budi/Data Science/Aktif

CREATE OR REPLACE TABLE akademik_dw.err_mahasiswa AS
SELECT *, 'NIM kosong' AS alasan, CURRENT_TIMESTAMP() AS dicatat_pada
FROM akademik_dw.raw_mahasiswa
WHERE nim IS NULL;
-- Harapan: 1 baris, Citra

-- ---------------------------------------------------------------------
-- 3. Tabel fakta: DDL partisi/cluster + lookup SCD digabung dalam CTAS
--    (pengganti CREATE TABLE + INSERT INTO di artikel)
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE akademik_dw.fact_nilai
PARTITION BY DATE_TRUNC(tanggal_nilai, MONTH)
CLUSTER BY prodi_key, mahasiswa_key
AS
SELECT
  m.mahasiswa_key, mk.mata_kuliah_key, p.prodi_key, s.semester_key,
  n.tanggal_nilai, n.nilai_akhir, mk.sks, n.bobot * mk.sks AS bobot_x_sks
FROM akademik_dw.stg_nilai n
JOIN akademik_dw.dim_mahasiswa   m  ON n.nim = m.nim
  AND n.tanggal_nilai BETWEEN m.berlaku_mulai AND m.berlaku_sampai  -- versi SCD yang berlaku
JOIN akademik_dw.dim_prodi       p  ON m.prodi = p.nama_prodi      -- prodi sesuai versi SCD
JOIN akademik_dw.dim_mata_kuliah mk ON n.kode_mk = mk.kode_mk
JOIN akademik_dw.dim_semester    s  ON n.kode_semester = s.kode_semester;
-- Harapan: 4 baris. Nilai Andi 20 Nov -> mahasiswa_key 101, prodi_key 10;
-- nilai Andi 5 Des -> mahasiswa_key 245, prodi_key 20.

SELECT * FROM akademik_dw.fact_nilai ORDER BY tanggal_nilai, mahasiswa_key;

-- ---------------------------------------------------------------------
-- 4. View dan kueri dengan filter partisi
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW akademik_dw.v_rata_nilai_prodi AS
SELECT p.nama_prodi, s.tahun_akademik, s.semester,
       AVG(f.nilai_akhir)              AS rata_nilai,
       COUNT(DISTINCT f.mahasiswa_key) AS jumlah_mahasiswa
FROM akademik_dw.fact_nilai f
JOIN akademik_dw.dim_prodi    p USING (prodi_key)
JOIN akademik_dw.dim_semester s USING (semester_key)
GROUP BY 1, 2, 3;

SELECT * FROM akademik_dw.v_rata_nilai_prodi;

-- Bandingkan "Bytes processed" kedua kueri ini di tab Job information.
SELECT * FROM akademik_dw.fact_nilai;

SELECT mahasiswa_key, nilai_akhir
FROM akademik_dw.fact_nilai
WHERE tanggal_nilai >= '2026-01-01' AND tanggal_nilai < '2027-01-01'
  AND prodi_key = 10;
-- Harapan: 1 baris (Andi, nilai 85)

-- ---------------------------------------------------------------------
-- 5. Data mart: materialized view
--    Kalau Sandbox menolak dengan error billingNotEnabled, ganti baris
--    pertama menjadi: CREATE OR REPLACE TABLE akademik_dw.mart_akademik_prodi_semester AS
-- ---------------------------------------------------------------------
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

SELECT * FROM akademik_dw.mart_akademik_prodi_semester;

-- ---------------------------------------------------------------------
-- 6. Drill-across nilai dan beasiswa
-- ---------------------------------------------------------------------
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
-- Harapan: baris true -> rata 80, 1 mahasiswa (Budi tetap dihitung 1 walau 2 beasiswa).
-- Baris false -> 2 "mahasiswa", padahal orangnya hanya Andi: dua versi SCD
-- (key 101 dan 245) jatuh di semester yang sama pada data contoh ini.
-- Untuk menghitung jumlah orang, hitung berdasarkan NIM, bukan mahasiswa_key.

-- ---------------------------------------------------------------------
-- 7. Validasi
-- ---------------------------------------------------------------------
SELECT
  (SELECT COUNT(*) FROM akademik_dw.fact_nilai)                            AS baris_dw,
  (SELECT SUM(jumlah_nilai) FROM akademik_dw.mart_akademik_prodi_semester) AS baris_mart;
-- Harapan: 4 dan 4

SELECT COUNT(*) AS orphan
FROM akademik_dw.fact_nilai f
LEFT JOIN akademik_dw.dim_prodi p USING (prodi_key)
WHERE p.prodi_key IS NULL;
-- Harapan: 0

SELECT mahasiswa_key, mata_kuliah_key, semester_key, COUNT(*) AS n
FROM akademik_dw.fact_nilai
GROUP BY 1, 2, 3
HAVING COUNT(*) > 1;
-- Harapan: tidak ada baris
