VSUnlock40 — Mở khóa 40 Layer cho Video Star (iOS)
Bundle: com.frontierdesign.videostar
================================================================

1. CÁI NÀY LÀM GÌ
- Hook runtime (Objective-C runtime, không cần substrate) vào app Video Star.
- Tự quét các class/method của app và:
  * ép các cờ kiểu isPro / isPremium / isPurchased / isUnlocked / isSubscribed /
    hasPro / canUseLayer... -> YES
  * ép các cờ kiểu isProLocked / requiresPurchase / needsUnlock... -> NO
  * ép các hàm giới hạn layer (maxLayers / layerLimit / maximumLayerCount /
    layersAllowed...) -> 40
- Hook thêm NSUserDefaults (boolForKey: / integerForKey:) cho key kiểu
  pro/purchase/unlock/multilayer/layer limit -> YES / 40.
- Hook SKPaymentTransaction transactionState -> Purchased.
- Kết quả: trong trình soạn Video Star, phần Lớp mở được tới Lớp 40 giống video.

2. FILE TRONG GÓI
- VSUnlock40.m            mã nguồn chính (Objective-C, -fobjc-arc)
- Makefile                build dylib bằng Theos (library) -> dùng để chèn ESign/GBox/Azule
- Makefile.jailbreak      build tweak cho máy jailbreak (Theos tweak.mk)
- VSUnlock40.plist        filter bundle (com.frontierdesign.videostar)
- build-macos.sh          build nhanh bằng clang trên Mac (không cần Theos)

3. BUILD — CÁCH A: THEOS (dylib để chèn bằng ESign / GBox / Azule / TrollStore)
  make
  -> dylib nằm ở:  .theos/obj/VSUnlock40.dylib

  CÁCH B: chỉ có Mac + Xcode Command Line Tools (nhanh nhất)
  bash build-macos.sh
  -> ra file VSUnlock40.dylib

  CÁCH C: máy jailbreak (Theos tweak)
  cp Makefile.jailbreak Makefile
  make package install

4. CÀI ĐẶT (KHÔNG JAILBREAK — phổ biến nhất)
  - Cần IPA Video Star ĐÃ DECRYPT (bản dump từ app store tải về máy).
  - Mở ESign (hoặc GBox/Azule):
      1) Nhập IPA vào ESign.
      2) Chọn "Chèn dylib / Chèn thư viện" -> chọn VSUnlock40.dylib.
      3) Sign (ký) rồi cài (Install).
  - Không có dylib tự chạy nếu không chèn: BẮT BUỘC dùng mục "Chèn dylib/chèn
    thư viện" của ESign chứ không phải chỉ ký suông.

5. KIỂM TRA
  - Mở app -> tạo video -> bấm vào nút số lớp: danh sách lớp phải có tới 40.
  - Log chạy ở: Documents/vs40.log trong sandbox app (xem bằng Filza nếu jailbreak,
    hoặc Console Center, hoặc bật tính năng "Document Sharing" của ESign khi sign).
    Log có dạng:
      [VS40] hook -[VSXxx isPro] -> YES
      [VS40] hook -[VSXxx maxLayerCount] -> 40
      [VS40] scan: N class trong app, hook thêm M method

6. NẾU KHÔNG ĂN THÌ LÀM GÌ
  - Gửi lại mình file vs40.log (hoặc ảnh chụp log): mình sẽ thêm đúng tên
    class/method thật của app để hook chính xác hơn.
  - Trường hợp Video Star dùng hằng số hardcode (không phải hàm) thì runtime hook
    không bắt được -> phải patch thẳng binary (mình làm tiếp được khi có file binary
    đã dump của app).

GHI CHÚ
- Code này viết theo hướng quét runtime tổng quát nên KHÔNG phụ thuộc tên class cụ thể;
  mình chưa chạy được trên máy iOS thật ở môi trường này (không có thiết bị/iOS SDK),
  hãy kiểm tra lại trên máy bạn rồi báo log để mình chỉnh.
- Dùng cho mục đích cá nhân trên máy của bạn.
