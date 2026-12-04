# Bằng chứng gốc — đợt đo 29–30/11/2026

Output và ảnh chụp gốc của đợt đo M1–M4. Phân tích và kết luận nằm ở [`../../docs/do-luong/do-luong.md`](../../docs/do-luong/do-luong.md).

| Thư mục | Nội dung |
|---|---|
| `M1/seg-core-2026-11-29.txt` | Lần chạy `seg-check.sh` lúc 16:54 UTC 29/11 (lần 4 trong diễn biến M1) |
| `M1/seg-core-2026-11-30.txt` | **Lần chạy chính thức** lúc 17:01 UTC 29/11 (00:01 ngày 30/11 giờ Việt Nam): 30 luồng, 0 sai |
| `M1/seg-gaps-2026-11-29.txt` | Chạy với [`policy-findings.csv`](../../scripts/measurement/policy-findings.csv): 2 khoảng trống audit tìm ra, kết quả **sau khi đã sửa** |
| `M1/seg-check-2026-11-29.png` | Ảnh chụp terminal của lần chạy 16:54 |
| `M2/certbot-certificates.png` | Ảnh chụp `certbot certificates` và log gia hạn, 29/11 |

- Output plaintext của M2, M3 (6 kịch bản) và M4 (12 lần đo time-to-block) đã dán nguyên văn trong `do-luong.md`, nên không lặp lại ở đây.
- Ảnh chụp lần thử M3 đầu tiên (quét từ Internet, 30/11 01:59) không đưa vào: lần đó không dùng được cho kết luận, và ảnh chứa IP public.
- Script và bảng kỳ vọng dùng để đo: [`../../scripts/measurement/`](../../scripts/measurement/).
