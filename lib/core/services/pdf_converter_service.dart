import 'package:flutter/foundation.dart';
import 'package:pdfx/pdfx.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class PdfConverterService {
  /// يقوم بتحويل صفحات ملف PDF المختار إلى صور عالية الدقة ورفعها مباشرة إلى Firebase Storage.
  /// يرجع Stream لتحديث حالة الواجهة أولاً بأول ونسبة الإنجاز.
  static Stream<Map<String, dynamic>> convertAndUploadPdf({
    required String filePath, // للمنصات العادية
    Uint8List? fileBytes,    // لنسخة الويب إن وجدت
    required String folderName, // المجلد الرئيسي مثلاً test_quran_pages
    required String mushafType, // نوع المصحف: madina أو shamrali
  }) async* {
    yield {
      'status': 'starting',
      'message': 'جاري قراءة وتحميل ملف الـ PDF...',
      'progress': 0.0,
      'current': 0,
      'total': 0,
    };

    PdfDocument? document;
    try {
      if (kIsWeb) {
        if (fileBytes == null || fileBytes.isEmpty) {
          throw Exception("ملفات الـ PDF فارغة للرفع");
        }
        document = await PdfDocument.openData(fileBytes);
      } else {
        if (filePath.isEmpty) {
          throw Exception("مسار ملف الـ PDF فارغ");
        }
        document = await PdfDocument.openFile(filePath);
      }

      final totalPages = document.pagesCount;
      if (totalPages <= 0) {
        throw Exception("ملف الـ PDF لا يحتوي على أي صفحات صالحة.");
      }
      if (totalPages > 604) {
        throw Exception("عدد الصفحات يتجاوز الحد المعتمد للمصحف (604 صفحة).");
      }
      if (folderName.trim() != 'quran_pages' ||
          !const ['madina', 'shamrali'].contains(mushafType)) {
        throw Exception("مسار صفحات المصحف غير معتمد.");
      }

      yield {
        'status': 'processing',
        'message': 'تم تحميل ملف الـ PDF بنجاح. يحتوي الملف على $totalPages صفحة. بدء المعالجة والرفع...',
        'progress': 0.0,
        'current': 0,
        'total': totalPages,
      };

      final Map<String, String> uploadedUrls = {};

      for (int i = 1; i <= totalPages; i++) {
        yield {
          'status': 'processing',
          'message': 'جاري رندرة وتحويل الصفحة $i من $totalPages...',
          'progress': (i - 1) / totalPages,
          'current': i,
          'total': totalPages,
        };

        // فتح الصفحة ورندرتها
        final page = await document.getPage(i);
        final pageImage = await page.render(
          width: page.width * 2, // مضاعفة الأبعاد مرتين لجودة أوضح للكلمات والتظليل
          height: page.height * 2,
          format: PdfPageImageFormat.png,
        );
        await page.close();

        if (pageImage == null || pageImage.bytes.isEmpty) {
          throw Exception("فشلت عملية رندرة الصفحة رقم $i");
        }
        if (pageImage.bytes.length > 12 * 1024 * 1024) {
          throw Exception("حجم الصفحة $i يتجاوز حد التخزين (12 ميجابايت).");
        }

        yield {
          'status': 'processing',
          'message': 'جاري رفع الصفحة $i من $totalPages إلى التخزين السحابي...',
          'progress': (i - 0.5) / totalPages,
          'current': i,
          'total': totalPages,
        };

        // الرفع لمستودع Firebase Storage
        final fileName = i.toString().padLeft(3, '0');
        // مسار الحفظ مثلاً test_quran_pages/madina/001.png
        final storagePath = '$folderName/$mushafType/$fileName.png';
        final storageRef = FirebaseStorage.instance.ref().child(storagePath);

        final uploadTask = storageRef.putData(
          pageImage.bytes,
          SettableMetadata(contentType: 'image/png'),
        );

        final snapshot = await uploadTask;
        final downloadUrl = await snapshot.ref.getDownloadURL();

        uploadedUrls[i.toString()] = downloadUrl;
      }

      yield {
        'status': 'saving',
        'message': 'تم رفع جميع الصفحات. جاري ربط وتحديث روابط الصفحات في قاعدة البيانات لتدعيم الوصول الهجين...',
        'progress': 0.98,
        'current': totalPages,
        'total': totalPages,
      };

      // تخزين الروابط في Firestore metadata لمطابقتها في الشاشات
      await FirebaseFirestore.instance
          .collection('metadata')
          .doc('pdf_pages_$mushafType')
          .set({
        'mushafType': mushafType,
        'folderName': folderName,
        'updatedAt': FieldValue.serverTimestamp(),
        'pages': uploadedUrls,
      }, SetOptions(merge: true));

      yield {
        'status': 'completed',
        'message': '✅ تم تحويل ورفع جميع الصفحات ($totalPages صفحة) بنجاح وحفظ روابطها بنمط هجين!',
        'progress': 1.0,
        'current': totalPages,
        'total': totalPages,
        'uploadedUrls': uploadedUrls,
      };
    } catch (e) {
      yield {
        'status': 'error',
        'message': '❌ حدث خطأ أثناء المعالجة: $e',
        'progress': 0.0,
        'current': 0,
        'total': 0,
      };
    } finally {
      // إغلاق الملف لتحرير الذاكرة
      await document?.close();
    }
  }
}
