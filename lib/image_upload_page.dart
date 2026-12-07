
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

class ImageUploadPage extends StatefulWidget {
  const ImageUploadPage({super.key});

  @override
  State<ImageUploadPage> createState() =>
      _ImageUploadPageState();
}

class _ImageUploadPageState extends State<ImageUploadPage> {

  // CLOUDINARY CONFIGURATION
  static const String cloudName = 'gk9y5jjk';
  static const String uploadPreset = 'student_image_upload';

  final ImagePicker picker = ImagePicker();

  Uint8List? selectedBytes;
  String? selectedName;
  String? uploadedUrl;

  bool selecting = false;
  bool uploading = false;

  bool get busy => selecting || uploading;

  // SHOW MESSAGE
  void showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 5),
      ),
    );
  }

  // SELECT IMAGE
  Future<void> selectImage() async {
    if (busy) return;

    setState(() {
      selecting = true;
    });

    try {
      final XFile? image = await picker.pickImage(
        source: ImageSource.gallery,
      );

      if (image == null) return;

      final extension =
          image.name.split('.').last.toLowerCase();

      if (!['jpg', 'jpeg', 'png'].contains(extension)) {
        showMessage('Select a JPG, JPEG, or PNG image.');
        return;
      }

      const maxBytes = 5 * 1024 * 1024;

      if (await image.length() > maxBytes) {
        showMessage('Select an image smaller than 5 MB.');
        return;
      }

      final bytes = await image.readAsBytes();

      if (!mounted) return;

      setState(() {
        selectedBytes = bytes;
        selectedName = image.name;
        uploadedUrl = null;
      });

    } catch (error) {
      showMessage('Unable to select image: $error');

    } finally {
      if (mounted) {
        setState(() {
          selecting = false;
        });
      }
    }
  }

  // UPLOAD IMAGE TO CLOUDINARY
  Future<void> uploadImage() async {
    if (busy) return;

    final bytes = selectedBytes;
    final filename = selectedName;

    if (bytes == null || filename == null) {
      showMessage('Please select an image first.');
      return;
    }

    // CHECK CLOUDINARY CONFIGURATION
    if (cloudName.isEmpty ||
        cloudName == 'YOUR_CLOUD_NAME') {
      showMessage('Enter your Cloudinary Cloud Name.');
      return;
    }

    if (uploadPreset.isEmpty) {
      showMessage('Enter your Cloudinary Upload Preset.');
      return;
    }

    final user = FirebaseAuth.instance.currentUser;

    if (user == null || user.isAnonymous) {
      showMessage('Please log in before uploading.');
      return;
    }

    setState(() {
      uploading = true;
    });

    final client = http.Client();

    try {
      // CLOUDINARY UPLOAD URL
      final url = Uri.https(
        'api.cloudinary.com',
        '/v1_1/$cloudName/image/upload',
      );

      // CREATE MULTIPART REQUEST
      final request = http.MultipartRequest(
        'POST',
        url,
      );

      request.fields['upload_preset'] = uploadPreset;

      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: filename,
        ),
      );

      // SEND REQUEST
      final streamedResponse = await client
          .send(request)
          .timeout(const Duration(seconds: 60));

      final response = await http.Response
          .fromStream(streamedResponse)
          .timeout(const Duration(seconds: 60));

      // CHECK RESPONSE
      if (response.statusCode != 200 &&
          response.statusCode != 201) {

        String errorMessage = response.body;

        try {
          final errorData =
              jsonDecode(response.body) as Map<String, dynamic>;

          final error = errorData['error'];

          if (error is Map<String, dynamic>) {
            errorMessage =
                error['message']?.toString() ?? response.body;
          }
        } catch (_) {
          // Keep original response body.
        }

        throw Exception(
          'Cloudinary Error (${response.statusCode}): '
          '$errorMessage',
        );
      }

      // DECODE RESPONSE
      final data =
          jsonDecode(response.body) as Map<String, dynamic>;

      final secureUrl = data['secure_url'];

      if (secureUrl is! String || secureUrl.isEmpty) {
        throw Exception('Cloudinary did not return an image URL.');
      }

      // SAVE THE IMAGE RECORD UNDER THE SIGNED-IN ACCOUNT
      if (FirebaseAuth.instance.currentUser?.uid != user.uid) {
        throw Exception('The account changed during upload.');
      }

      try {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .collection('uploads')
            .add({
          'imageUrl': secureUrl,
          'publicId': data['public_id'] as String,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {
        throw Exception(
          'The image reached Cloudinary, but its record '
          'could not be saved in Firestore. '
          'Check the database before uploading again.',
        );
      }

      if (!mounted) return;

      setState(() {
        uploadedUrl = secureUrl;
      });

      showMessage('Image uploaded and linked to your account!');

    } catch (error) {
      showMessage('Upload failed: $error');

    } finally {
      client.close();

      if (mounted) {
        setState(() {
          uploading = false;
        });
      }
    }
  }

  // BUILD UI
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cloudinary Image Upload'),
        backgroundColor: Colors.indigo,
        foregroundColor: Colors.white,
      ),

      body: ListView(
        padding: const EdgeInsets.all(20),

        children: [

          const Icon(
            Icons.cloud_upload,
            size: 80,
            color: Colors.indigo,
          ),

          const SizedBox(height: 16),

          const Text(
            'Upload Your Image',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            'Select a JPG or PNG image smaller than 5 MB.',
            textAlign: TextAlign.center,
          ),

          const SizedBox(height: 24),

          // SELECT IMAGE BUTTON
          OutlinedButton.icon(
            onPressed: busy ? null : selectImage,
            icon: const Icon(Icons.photo_library),
            label: Text(
              selecting ? 'Selecting...' : 'Select Image',
            ),
          ),

          const SizedBox(height: 16),

          // IMAGE PREVIEW
          if (selectedBytes != null) ...[
            Text(
              selectedName!,
              textAlign: TextAlign.center,
            ),

            const SizedBox(height: 12),

            Image.memory(
              selectedBytes!,
              height: 220,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) {
                return const SizedBox(
                  height: 120,
                  child: Center(
                    child: Text('Unable to preview this image.'),
                  ),
                );
              },
            ),

          ] else
            Container(
              height: 180,
              alignment: Alignment.center,
              color: Colors.grey.shade200,
              child: const Text('No image selected'),
            ),

          const SizedBox(height: 20),

          // UPLOAD BUTTON
          ElevatedButton.icon(
            onPressed: busy || selectedBytes == null
                ? null
                : uploadImage,

            icon: const Icon(Icons.cloud_upload),

            label: Text(
              uploading ? 'Uploading...' : 'Upload Image',
            ),

            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.indigo,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.all(15),
            ),
          ),

          // UPLOAD PROGRESS
          if (uploading) ...[
            const SizedBox(height: 16),

            const LinearProgressIndicator(),

            const SizedBox(height: 8),

            const Text(
              'Uploading image to Cloudinary...',
              textAlign: TextAlign.center,
            ),
          ],

          // SUCCESSFUL UPLOAD
          if (uploadedUrl != null) ...[
            const SizedBox(height: 28),

            const Text(
              'Uploaded Image',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 12),

            Image.network(
              uploadedUrl!,
              height: 220,
              fit: BoxFit.contain,

              errorBuilder: (context, error, stackTrace) {
                return const Text(
                  'Image uploaded, but preview could not be loaded.',
                );
              },
            ),

            const SizedBox(height: 16),

            const Text(
              'Cloudinary Image URL',
              style: TextStyle(
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 8),

            SelectableText(uploadedUrl!),
          ],
        ],
      ),
    );
  }
}
