import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:excel/excel.dart';
import 'package:rcspos/services/posconfig_service.dart';

class ExportService {

  /// Export a list of maps to PDF
  static Future<void> exportToPdf({
    required BuildContext context,
    required List<Map<String, dynamic>> data,
    required String title,
    required List<String> headers,
  }) async {
    final pdf = pw.Document();
       final logoData = await rootBundle.load('assets/rcslogo.png');
    final logoImage = pw.MemoryImage(logoData.buffer.asUint8List());

final posService = POSConfigService();
final shopAddress = await posService.getShopAddress();
final shopOwner = await posService.getShopOwnerName();


    final pdfData = data.map((row) {
      return headers.map((h) => row[h]?.toString() ?? '').toList();
    }).toList();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
 header: (pw.Context context) {
  if (context.pageNumber == 1) {
    final now = DateFormat('dd-MM-yyyy hh:mm a').format(DateTime.now());

    return pw.Column(
      children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            // LEFT SIDE: Shop details
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text("Shop Address:", style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                pw.Text(shopAddress, style: pw.TextStyle(fontSize: 9)),
                pw.Text("Owner: $shopOwner", style: pw.TextStyle(fontSize: 9)),
              ],
            ),

            // CENTER: Logo
            pw.Center(
              child: pw.Image(logoImage, width: 100, height: 50),
            ),

            // RIGHT SIDE: POS details
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text("RCS POS", style: pw.TextStyle(fontSize: 9)),
                pw.Text("Generated on", style: pw.TextStyle(fontSize: 9)),
                pw.Text(now, style: pw.TextStyle(fontSize: 9)),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 6),
        pw.Divider(thickness: 1, color: PdfColors.black),
        pw.SizedBox(height: 4),

        // Report title
        pw.Text(
          "ORDERS REPORT",
          style: pw.TextStyle(
            fontSize: 12,
            fontWeight: pw.FontWeight.bold,
          ),
          textAlign: pw.TextAlign.center,
        ),
        pw.SizedBox(height: 4),
      ],
    );
  } else {
    return pw.Container();
  }
},

     
        build: (context) => [
          pw.Table.fromTextArray(
            headers: headers,
            data: pdfData,
            border: pw.TableBorder.all(color: PdfColors.grey),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
            cellStyle: pw.TextStyle(fontSize: 10),
            cellAlignment: pw.Alignment.centerLeft,
          )
        ],
                footer: (pw.Context context) {
  final now = DateFormat('dd-MM-yyyy hh:mm a').format(DateTime.now());
  return pw.Container(
    margin: const pw.EdgeInsets.only(top: 10),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          'Page ${context.pageNumber} of ${context.pagesCount}',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
        ),
        pw.Text(
          'Generated on $now',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
        ),
      ],
    ),
  );
},

      ),
    );

    final bytes = await pdf.save();

    // Get Downloads folder path
    Directory? directory;
    if (Platform.isAndroid) {
      directory = await getExternalStorageDirectory();
    } else if (Platform.isIOS) {
      directory = await getApplicationDocumentsDirectory();
    } else {
      directory = await getDownloadsDirectory();
    }

    final path = "${directory!.path}/${title.replaceAll(' ', '_')}_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.pdf";
    final file = File(path);
    await file.writeAsBytes(bytes);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$title exported to PDF at: $path')),
    );
  }

  /// Export a list of maps to Excel
  static Future<void> exportToExcel({
    required BuildContext context,
    required List<Map<String, dynamic>> data,
    required String title,
    required List<String> headers,
  }) async {
    final excel = Excel.createExcel();
    final sheet = excel[excel.getDefaultSheet()!];

    sheet.appendRow(headers);
    for (var row in data) {
      sheet.appendRow(headers.map((h) => row[h]?.toString() ?? '').toList());
    }

    final fileBytes = excel.encode()!;

    // Get Downloads folder path
    Directory? directory;
    if (Platform.isAndroid) {
      directory = await getExternalStorageDirectory();
    } else if (Platform.isIOS) {
      directory = await getApplicationDocumentsDirectory();
    } else {
      directory = await getDownloadsDirectory();
    }

    final path = "${directory!.path}/${title.replaceAll(' ', '_')}_${DateFormat('ddMMyyyy_HHmmss').format(DateTime.now())}.xlsx";
    final file = File(path);
    await file.writeAsBytes(fileBytes);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$title exported to Excel at: $path')),
    );
  }
}
