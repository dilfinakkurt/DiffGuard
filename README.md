# DiffGuard – AI Code Review Risk Analyzer

**DiffGuard**, yapay zekâ araçlarıyla günde 10.000+ satır kod üretilen projelerde düşen kod inceleme kalitesini korumak için geliştirilmiş, Ruby 3.4 tabanlı bir Git diff risk analizi ve öncelikli inceleme kuyruğu CLI aracıdır.

## Vaka Kartı

| Alan | Değer |
| :--- | :--- |
| **Problem** | Yapay zekâ ile günde 10.000 satır kod üretimi sonucunda kod inceleme kalitesinin düşmesi ve kritik hataların gözden kaçması |
| **İyileşen Parametre** | Kod üretim hızı (satır/gün) |
| **Bozulan Parametre** | Kod inceleme kalitesi (riskli değişikliklerin tespit oranı / Recall, %) |
| **Ek Ölçüm** | Kod inceleme süresi (saniye), İnceleme kuyruğu oluşturma süresi (ms), Jev karar süresi (ms) |
| **TRIZ Çözümü** | **1. İlke – Bölümleme (Segmentation)** ve **Koşulda Ayırma (Separation upon Condition)** |

## TRIZ İlkesi ve Uygulanışı

1. **Bölümleme (`lib/diffguard/segmenter.rb`)**: Büyük Git diff çıktıları dosya ve hunk sınırlarına göre ayrıştırılır; büyük hunk'lar `max_lines` eşiğine göre küçük, bağımsız `CodeChange` parçalarına bölünür.
2. **Koşulda Ayırma (`lib/diffguard/risk_classifier.rb`, `lib/diffguard/review_queue.rb`)**: Her kod parçası Jev kararına göre 4 ayrı inceleme kuyruğuna ayrılır:
   - `HIGH` → **Öncelikli inceleme**
   - `MEDIUM` → **Normal inceleme**
   - `LOW` → **Hızlı inceleme**
   - `NONE` → **Manuel inceleme**

## Jev System 1 Karar Noktası ve Seçenekleri

Karar seçenekleri `data/risk_options.json` dosyasında kapalı küme olarak tanımlıdır: `HIGH`, `MEDIUM`, `LOW`, `NONE`.
- Model yalnızca bu dört seçenekten birini JSON formatında döndürebilir.
- `NONE` veya geçersiz/bozuk JSON yanıtlarında uygulama tahminde bulunmaz, değişikliği güvenli şekilde **Manuel inceleme** kuyruğuna yönlendirir.
- `rand()`, sabit olasılık veya modele yüzde ürettirme kullanılmaz; karar süresi `CLOCK_MONOTONIC` ile milisaniye cinsinden ölçülür.
- Gerçek API bağlantısı `Net::HTTP` + `JSON` ve `ENV.fetch` ile yapılandırılabilir (`config/jev.json`).

## Öncesi / Sonrası Ölçüm Tablosu (5 Bağımsız Koşu)

`data/benchmark_dataset.json` (16 sentetik değişiklik, inceleme kapasitesi: 8) üzerinde `ruby bin/diffguard benchmark` ile alınan gerçek ölçüm sonuçları:

| Yöntem | İnceleme Süresi (s) Ort (Min–Maks) | Riskli Tespit Oranı (Recall %) Ort (Min–Maks) | Kuyruk Süresi (ms) Ort (Min–Maks) | Jev Karar Süresi (ms) Ort (Min–Maks) |
| :--- | :--- | :--- | :--- | :--- |
| **Öncesi** (Önceliklendirmesiz) | 1.1200s (1.1200–1.1201) | 44.44% (44.44–44.44) | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |
| **Sonrası** (DiffGuard + Jev) | 0.5615s (0.5606–0.5623) | 88.89% (88.89–88.89) | 0.020 (0.013–0.044) | 1.439 (0.554–2.261) |

- **Risk Dağılımı:** `HIGH: 5`, `MEDIUM: 4`, `LOW: 5`, `NONE: 2`
- **Oyunlaştırma Karnesi:** `A+` | **Toplam Puan:** `60` (Kritik +10: 5, Kaçırılan -15: 0, NONE Manuel +5: 2, Gereksiz HIGH -5: 0)

## Kurulum ve Çalıştırma Komutları

Ön koşul: Ruby 3.4 (`.ruby-version`). Ek gem kurulumu gerekmez; standart kütüphane (`Net::HTTP`, `JSON`, `Open3`, `Minitest`) kullanılır.

```bash
# Gerçek Jev API yapılandırması ile analiz
ruby bin/diffguard analyze
ruby bin/diffguard analyze --path ./ornek-proje

# Çevrimdışı FakeModel ile analiz
ruby bin/diffguard analyze --path . --fake

# 5 bağımsız koşuluk benchmark çalıştırma
ruby bin/diffguard benchmark

# Son benchmark veya analiz raporunu görüntüleme
ruby bin/diffguard report
```

## Test Komutu

Testler gerçek API'ye bağlanmadan `DiffGuard::FakeModel` ile çalışır:

```bash
ruby -Ilib:test test/run_all.rb
```

## Yapamadıklarım

- **Canlı API ile 5 Koşuluk Benchmark:** Gerçek Gemini API (`gemini-3.5-flash-lite`) ile canlı `analyze` doğrulandı (`5.4191 s`, ort. karar süresi `1644.379 ms`); ancak kota ve hız sınırları nedeniyle 5 tekrarlı benchmark tablosu deterministik `FakeModel` üzerinden ölçüldü. Canlı API ile çalıştırmak için `DIFFGUARD_JEV_API_KEY` ortam değişkeni tanımlanarak `ruby bin/diffguard analyze` kullanılabilir.
