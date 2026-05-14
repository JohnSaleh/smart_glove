import 'dart:convert';
import 'package:flutter/material.dart';
import 'dart:async';
import 'package:smart_glove/core/localization/app_localizations.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

class SensorScreen extends StatefulWidget {
  @override
  _SensorScreenState createState() => _SensorScreenState();
}

class _SensorScreenState extends State<SensorScreen> {
  // ================= FLEX DATA =================
  int ebham = 0;
  int sababa = 0;
  int wosta = 0;
  int bensr = 0;
  int khansr = 0;

  // ================= EMG DATA =================
  double rms = 0;
  double mav = 0;
  double variance = 0;
  int zeroCross = 0;
  int peak = 0;

  // ================= SERVO ANGLES =================
  double servoEbham = 0;
  double servoSababa = 180;
  double servoWosta = 180;
  double servoBensr = 0;
  double servoKhansr = 90;

  // ================= BLE VARIABLES =================
  BluetoothDevice? connectedDevice;
  BluetoothCharacteristic? targetCharacteristic;
  StreamSubscription<List<ScanResult>>? scanSubscription;
  bool isConnected = false;

  final String targetDeviceName = "ESP32_BLE_Test";
  final String targetServiceUuid = "4fafc201-1fb5-459e-8fcc-c5c9c331914b";
  final String targetCharacteristicUuid =
      "beb5483e-36e1-4688-b7f5-ea07361b26a8";
  final String targetTxUuid = "12345678-1234-5678-1234-56789abcdef0";

  Future getPermissions() async {
    try {
      await Permission.bluetooth.request();
      await Permission.bluetoothScan.request();
      await Permission.bluetoothConnect.request();
      await Permission.location.request();
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  @override
  void initState() {
    super.initState();
    // Get permissions, then automatically start the BLE connection process
    getPermissions().then((_) {
      connectToESP32();
    });
  }

  @override
  void dispose() {
    // Clean up the BLE connection when leaving the screen
    scanSubscription?.cancel();
    if (connectedDevice != null) {
      connectedDevice!.disconnect();
    }
    super.dispose();
  }

  // ================= BLE CONNECTION =================
  Future<void> connectToESP32() async {
    // 1. Check if Bluetooth is actually turned on
    BluetoothAdapterState state = await FlutterBluePlus.adapterState.first;

    if (state != BluetoothAdapterState.on) {
      debugPrint("Bluetooth is off. Aborting scan.");

      // Show an alert dialog to the user
      if (mounted) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text("Bluetooth Required"),
            content: const Text(
              "Please turn on Bluetooth in your phone's settings to connect to the Smart Glove.",
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.pop(context);
                }, // Close the dialog and go back to the previous screen
                child: const Text("OK"),
              ),
            ],
          ),
        );
      }
      return; // Exit the function before starting the scan
    }

    // 2. Proceed with the scan if Bluetooth is on
    debugPrint("Starting BLE scan...");
    await FlutterBluePlus.startScan(timeout: const Duration(seconds: 5));

    scanSubscription = FlutterBluePlus.scanResults.listen((results) async {
      for (ScanResult r in results) {
        if (r.device.platformName == targetDeviceName) {
          debugPrint("Found target device: ${r.device.platformName}");

          await FlutterBluePlus.stopScan();

          try {
            await r.device.connect();
            setState(() {
              connectedDevice = r.device;
              isConnected = true;
            });
            debugPrint("Successfully connected to ${r.device.platformName}!");

            List<BluetoothService> services = await r.device.discoverServices();

            for (BluetoothService service in services) {
              if (service.uuid.toString() == targetServiceUuid) {
                for (BluetoothCharacteristic characteristic
                    in service.characteristics) {
                  // Setup RX (Sending to ESP32)
                  if (characteristic.uuid.toString() ==
                      targetCharacteristicUuid) {
                    targetCharacteristic = characteristic;
                    debugPrint("Target Characteristic found!");

                    String messageToSend = "Hello from Smart Glove!";
                    await targetCharacteristic!.write(messageToSend.codeUnits);
                    debugPrint("Sent initial data to ESP32 successfully.");
                  }

                  // Setup TX (Receiving from ESP32)
                  if (characteristic.uuid.toString() == targetTxUuid) {
                    debugPrint(
                      "Target Characteristic (TX) found! Enabling notify...",
                    );

                    await characteristic.setNotifyValue(true);

                    characteristic.onValueReceived.listen((value) {
                      String data = String.fromCharCodes(value);
                      debugPrint("RAW: $data");

                      List<String> parts = data.split(',');

                      if (parts.length >= 10) {
                        setState(() {
                          // FLEX
                          ebham = int.tryParse(parts[0]) ?? 0;
                          sababa = int.tryParse(parts[1]) ?? 0;
                          wosta = int.tryParse(parts[2]) ?? 0;
                          bensr = int.tryParse(parts[3]) ?? 0;
                          khansr = int.tryParse(parts[4]) ?? 0;

                          // EMG
                          rms = double.tryParse(parts[5]) ?? 0;
                          mav = double.tryParse(parts[6]) ?? 0;
                          variance = double.tryParse(parts[7]) ?? 0;
                          zeroCross = int.tryParse(parts[8]) ?? 0;
                          peak = int.tryParse(parts[9]) ?? 0;
                        });
                      }
                    });
                  }
                }
              }
            }
          } catch (e) {
            debugPrint("Error interacting with BLE device: $e");
          }
        }
      }
    });

    await Future.delayed(const Duration(seconds: 5));
    scanSubscription?.cancel();
  }

  // ================= FETCH DATA =================
  Future<void> fetchData() async {}

  // ================= SEND SERVO COMMAND =================
  String getAllServoAngles() {
    int thumb = servoEbham.toInt();
    int index = servoSababa.toInt();
    int middle = servoWosta.toInt();
    int ring = servoBensr.toInt();
    int pinky = servoKhansr.toInt();

    return "$thumb,$index,$middle,$ring,$pinky";
  }

  Future<void> sendServoCommand() async {
    await targetCharacteristic!.write(getAllServoAngles().codeUnits);
  }

  // ================= WIDGETS =================
  Widget buildSlider(String title, double value, Function(double) onChanged) {
    return Column(
      children: [
        Text(
          "$title: ${value.toInt()}",
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        Slider(
          value: value,
          min: 0,
          max: 180,
          divisions: 180,
          label: value.toInt().toString(),
          onChanged: (newValue) {
            setState(() {
              onChanged(newValue);
            });
          },
          onChangeEnd: (newValue) {
            sendServoCommand();
          },
        ),
        SizedBox(height: 10),
      ],
    );
  }

  Widget buildText(String title, dynamic value) {
    return Text(
      "$title: $value",
      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
    );
  }

  // ================= BUILD UI =================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('glove_control_emg')),
        actions: [
          // Added a small indicator to show if BLE is connected
          Icon(
            isConnected ? Icons.bluetooth_connected : Icons.bluetooth_disabled,
            color: isConnected ? Colors.greenAccent : Colors.redAccent,
          ),
          SizedBox(width: 16),
        ],
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: Column(
          children: [
            SizedBox(height: 10),

            // ===== FLEX DATA =====
            buildText(context.tr('finger_thumb'), ebham),
            buildText(context.tr('finger_index'), sababa),
            buildText(context.tr('finger_middle'), wosta),
            buildText(context.tr('finger_ring'), bensr),
            buildText(context.tr('finger_pinky'), khansr),
            SizedBox(height: 20),

            // ===== EMG DATA =====
            buildText("RMS", rms.toStringAsFixed(2)),
            buildText("MAV", mav.toStringAsFixed(2)),
            buildText("Variance", variance.toStringAsFixed(2)),
            buildText("ZeroCross", zeroCross),
            buildText("Peak", peak),
            SizedBox(height: 30),

            Divider(),
            SizedBox(height: 10),
            Text(
              context.tr('servo_control'),
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Colors.blue,
              ),
            ),
            SizedBox(height: 10),

            // ===== SERVO SLIDERS =====
            buildSlider(
              context.tr('finger_thumb_servo'),
              servoEbham,
              (v) => servoEbham = v,
            ),
            buildSlider(
              context.tr('finger_index_servo'),
              servoSababa,
              (v) => servoSababa = v,
            ),
            buildSlider(
              context.tr('finger_middle_servo'),
              servoWosta,
              (v) => servoWosta = v,
            ),
            buildSlider(
              context.tr('finger_ring_servo'),
              servoBensr,
              (v) => servoBensr = v,
            ),
            buildSlider(
              context.tr('finger_pinky_servo'),
              servoKhansr,
              (v) => servoKhansr = v,
            ),

            SizedBox(height: 30),
          ],
        ),
      ),
    );
  }
}
