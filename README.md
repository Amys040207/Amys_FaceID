<p align="center">
  <img src="docs/images/vi-hero.webp" alt="Amys_FaceID" width="100%">
</p>

<p align="center">
  <img alt="macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-1d2050?style=flat-square&logo=apple&logoColor=white">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI-f0703c?style=flat-square&logo=swift&logoColor=white">
  <img alt="MIT" src="https://img.shields.io/badge/license-MIT-8a5cf0?style=flat-square">
</p>

<p align="center"><b>Tiếng Việt</b> · <a href="README.en.md">English</a></p>

Mở khoá Mac bằng webcam: nhìn vào máy, bé mochi ở tai thỏ nhận ra bạn là vào. Khuôn mặt và mật khẩu được mã hoá, chỉ nằm trên máy bạn.

> [!WARNING]
> **Tiện hơn, chứ không an toàn bằng Face ID hay Touch ID của Apple.** Webcam chỉ thấy ảnh phẳng, nên video quay mặt bạn vẫn có thể qua được. [Xem chi tiết](#an-toàn)

## 🌱 Gặp bé mochi

<table>
<tr>
<td width="25%" align="center" valign="top"><img src="docs/images/mochi-scan.webp" alt="Đang tìm" width="150"><br><b>Đang tìm</b><br>Mắt nhìn theo bạn</td>
<td width="25%" align="center" valign="top"><img src="docs/images/mochi-ok.webp" alt="Đúng bạn rồi!" width="150"><br><b>Đúng bạn rồi!</b><br>Mở khoá máy</td>
<td width="25%" align="center" valign="top"><img src="docs/images/mochi-no.webp" alt="Ai đây?" width="150"><br><b>Ai đây?</b><br>Lắc đầu với người lạ</td>
<td width="25%" align="center" valign="top"><img src="docs/images/mochi-wear.webp" alt="Vẫn nhận ra" width="150"><br><b>Vẫn nhận ra</b><br>Đeo kính, khẩu trang theo bạn</td>
</tr>
</table>

## 🚀 Bắt đầu dùng

<table>
<tr>
<td width="50%" valign="top"><img src="docs/images/vi-step1.webp" alt="Chọn ngôn ngữ"><br><b>1. Chọn ngôn ngữ</b><br>Mở app lên, chọn Tiếng Việt hoặc English.</td>
<td width="50%" valign="top"><img src="docs/images/vi-step2.webp" alt="Cho phép 2 quyền"><br><b>2. Cho phép 2 quyền</b><br>Camera để thấy bạn, Trợ năng để nhập mật khẩu hộ.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/images/vi-step3.webp" alt="Quét khuôn mặt"><br><b>3. Quét khuôn mặt</b><br>Nhìn camera, xoay đầu chậm một vòng. Sau đó nhập mật khẩu máy một lần.</td>
<td width="50%" valign="top"><img src="docs/images/vi-step4.webp" alt="Kính, khẩu trang"><br><b>4. Kính, khẩu trang</b><br>Hay đeo thì quét thêm, không thì bấm Bỏ qua.</td>
</tr>
</table>

**Xong!** Từ giờ khoá máy rồi nhìn vào là mở. Nếu trượt, rê chuột vào tai thỏ để quét lại.

> [!TIP]
> Mochi trên thanh menu đang **ngủ** nghĩa là app đang tắt. Bấm vào bé và chọn **Bật bằng Touch ID**.

## ✨ Trong app có gì

<p align="center"><img src="docs/images/vi-settings.webp" alt="Cài đặt" width="100%"></p>

<table>
<tr>
<td width="50%" valign="top"><img src="docs/images/vi-faces.webp" alt="Nhiều khuôn mặt"><br><b>Nhiều khuôn mặt</b><br>Thêm người nhà, hoặc quét thêm lúc đeo kính, khẩu trang.</td>
<td width="50%" valign="top"><img src="docs/images/vi-visitors.webp" alt="Người lạ"><br><b>Người lạ</b><br>Ghi lại lần mở khoá trượt. Chụp ảnh và gửi về email là tuỳ chọn.</td>
</tr>
</table>

Những phần này bật, tắt được trong Cài đặt:

| | |
|---|---|
| 🚶 **Tự khoá khi rời máy** | Không thấy bạn nữa thì khoá máy |
| 🔑 **Hộp hỏi mật khẩu của macOS** | Thêm nút dùng khuôn mặt thay cho gõ |
| 🌙 **Phòng tối** | Viền màn hình sáng lên để camera thấy bạn |
| 📍 **Địa điểm tin cậy** | Chỉ hoạt động ở nơi hoặc Wi-Fi bạn chọn |

Mac không có tai thỏ vẫn dùng được: mochi hiện trong một viên thuốc nhỏ.

## 📦 Cài đặt

<p align="center"><a href="https://github.com/Amys040207/Amys_FaceID/releases/latest"><img alt="Tải Amys_FaceID" src="docs/images/vi-download.webp" width="320"></a></p>

1. Tải file `.dmg` ở [trang Release](https://github.com/Amys040207/Amys_FaceID/releases/latest), mở ra rồi kéo **Amys_FaceID** vào **Applications**.
2. Mở app. Nếu macOS chặn, vào **Cài đặt hệ thống → Quyền riêng tư & Bảo mật**, kéo xuống bấm **Vẫn mở**.
3. Làm theo bé mochi 🌱

Cần **macOS 15** trở lên, Mac chip M hoặc Mac Intel có chip T2.

<details>
<summary><b>Tự build từ code</b></summary>
<br>

Cần **Xcode 26** trở lên.

```bash
git clone https://github.com/Amys040207/Amys_FaceID.git
cd Amys_FaceID
open Amys_FaceID.xcodeproj
```

Trong Xcode, chọn team của bạn ở **Signing & Capabilities**, rồi bấm **⌘R**.

</details>

## Tìm hiểu thêm

<a id="an-toàn"></a>

<details>
<summary><b>🔒 An toàn tới đâu?</b></summary>
<br>

- Bật kiểm tra người thật mức **Kỹ** thì chặn được khá tốt ảnh in và ảnh trên điện thoại.
- **Không** chặn chắc chắn được video quay mặt bạn.
- macOS không cho app ngoài tự đăng nhập, nên app mở khoá bằng cách gõ mật khẩu bạn đã lưu.

Chỉ nên dùng nếu bạn chấp nhận những điều trên.

</details>

<details>
<summary><b>🛡️ Dữ liệu của tôi đi đâu?</b></summary>
<br>

Không đi đâu cả, mọi thứ chạy trên máy bạn. Chỉ khi bạn tự bật gửi email thì app mới gửi thư, từ hộp thư của bạn về chính nó.

- **Khuôn mặt:** mỗi khung hình được đổi thành 512 con số rồi bỏ ảnh đi. Các con số được mã hoá AES-GCM.
- **Mật khẩu:** được mã hoá, khoá giải mã do Secure Enclave (bản tải sẵn) hoặc Keychain (bản tự build) giữ, phải có Touch ID hoặc mật khẩu máy mới mở được.
- **Ảnh người lạ:** mặc định tắt. Nếu bật, ảnh cũng được mã hoá và tự xoá sau 30 ngày. Muốn nhận qua Gmail thì thiết lập ở Cài đặt → Người lạ, bằng mật khẩu ứng dụng của Google.
- **Vị trí:** chỉ dùng khi bạn bật Địa điểm tin cậy.

Bạn xoá được tất cả bất cứ lúc nào trong Cài đặt.

</details>

<details>
<summary><b>❓ Câu hỏi hay gặp</b></summary>
<br>

**Mac Intel dùng được không?** Bản tải sẵn cần Mac Intel có chip T2 và macOS 15 trở lên.

**Sao macOS chặn app?** Vì app chưa được Apple xác nhận (cần tài khoản trả phí). Bấm **Vẫn mở** một lần là xong.

**Cập nhật bản mới thế nào?** App tự báo khi có bản mới, bấm **Cài đặt cập nhật** là nó tự tải, tự cài rồi mở lại. Muốn xem ngay thì vào Cài đặt → Giới thiệu. Đang dùng bản 1.5.1 trở về trước thì tải tay thêm một lần, macOS sẽ hỏi lại quyền Camera và Trợ năng lần đó. Bản tự build không tự cập nhật.

**Hay trượt khi đeo khẩu trang?** Vào Cài đặt → Khuôn mặt, đeo khẩu trang rồi quét thêm. Chỉ cần nhìn camera vài giây, không phải xoay đầu.

**Dùng cho website hay `sudo` được không?** Không. Nút khuôn mặt chỉ có ở hộp hỏi mật khẩu của chính macOS.

</details>

Chi tiết kỹ thuật có trong [bản tiếng Anh](README.en.md#under-the-hood).

---

**Góp ý, báo lỗi:** [Issues](https://github.com/Amys040207/Amys_FaceID/issues)<br>
**Cảm ơn:** [The Boring Notch](https://github.com/TheBoredTeam/boring.notch) (chuyển động ở tai thỏ) · [InsightFace](https://github.com/deepinsight/insightface) (mô hình ArcFace) · [Alcove](https://tryalcove.com) (cảm hứng thiết kế)<br>
**Giấy phép:** [MIT](LICENSE) © Amys James, thông tin bản quyền đầy đủ trong [LICENSE](LICENSE)
