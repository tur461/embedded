#include <ESP8266WiFi.h>
#include <PubSubClient.h>
// we'll be using i2c lcd lib instead
#include <LiquidCrystal.h>
#include <PZEMFast.h>

// pin constants

#define RELAY_S1 0
#define RELAY_S2 2
// on deployment, use rx and tx pins (3, 1)
#define PZEM_RX_MICRO_TX 12
#define PZEM_TX_MICRO_RX 13

// LiquidCrystal lcd(5, 4, 12, 2, 3, 15);


PZEMFast pzem(PZEM_RX_MICRO_TX, PZEM_TX_MICRO_RX);

const char* ssid="TPlink_tur461";
const char* password="Wifi2ghz@tur461";
const char* mqtt_server="192.168.1.101";

WiFiClient espClient;
PubSubClient client(espClient);

float voltage;
float current;
float power;
float energy;
bool alarm;
float frequency;
float powerFactor;

float threshold_s1 = 0.100;
float threshold_s2 = 0.200;

bool usingS1 = true;

void setup_wifi() {
    Serial.print("Connecting to Wi-Fi: "); Serial.println(ssid);
    WiFi.begin(ssid, password, 0, NULL, true);
    int retries = 0;
    while (WiFi.status() != WL_CONNECTED && retries < 20) {
        delay(500);
        Serial.print(".");
        retries++;
    }

    if(WiFi.status() == WL_CONNECTED){
        Serial.println("\nWi-Fi connected!");
        Serial.print("IP: "); Serial.println(WiFi.localIP());
    } else {
        Serial.println("\nWi-Fi connection failed. Continuing without Wi-Fi.");
    }
}

void mqttReconnect(){
    while(!client.connected()){
        client.connect("power-node");
    }
}

void readPZEM(){
  if(pzem.update())
    {
      voltage = pzem.voltage();
      current = pzem.current();
      power = pzem.power();
      energy = pzem.energy();
      frequency = pzem.frequency();
      powerFactor = pzem.powerFactor();
      alarm = pzem.alarm();

      Serial.print("Voltage: ");
      Serial.println(voltage);
      
      Serial.print("Current: ");
      Serial.println(current);

      Serial.print("Power: ");
      Serial.println(power);
      
      Serial.print("Energy: ");
      Serial.println(energy);
      
      Serial.print("Power Factor: ");
      Serial.println(powerFactor);
      
      Serial.print("Frequency: ");
      Serial.print(frequency);
      Serial.println(" HZ");
    }
}

bool controlChangeover() {

    float units = energy;

    if(usingS1 && units > threshold_s1){
        digitalWrite(RELAY_S1, LOW);
        digitalWrite(RELAY_S2, HIGH);
        usingS1 = false;
    }

    if(!usingS1 && units > threshold_s2){
        sendData("\"alert\": 1");
        displayLCD("High usage, shut down");

        return true;
    }

    return false;
}

// void displayLCD() {
//     lcd.setCursor(0,0);
//     lcd.print("V:"); lcd.print(voltage); lcd.print("  ");
//
//     lcd.setCursor(0,1);
//     lcd.print("P:"); lcd.print(power); lcd.print("   ");
// }

void sendData(String extra){

    String payload = "{";
    payload += "\"voltage\":"+String(voltage)+",";
    payload += "\"current\":"+String(current)+",";
    payload += "\"power\":"+String(power)+",";
    payload += "\"energy\":"+String(energy);
    payload += "\"pf\":"+String(powerFactor);
    payload += "\"freq\":"+String(frequency);
    payload += "\"alarm\":"+String(alarm ? 1 : 0);
    payload += extra;
    payload += "}";

    Serial.println(String("Data: ") + payload);
    // client.publish("power/node1",payload.c_str());
}

void setup() {
    Serial.begin(115200);
    // lcd.begin(16,2);
    // lcd.print("Booting...");
    Serial.println("=== ESP8266 Starting ===");

    pinMode(RELAY_S1, OUTPUT);
    pinMode(RELAY_S2, OUTPUT);


    setup_wifi();

    Serial.println("Setup complete!");
}

void loop() {
    readPZEM();
    if (!controlChangeover()) {
      // displayLCD();
      sendData("");
    }

    delay(2000); // 2s delay for readability
}

void loop_old(){

    // if(!client.connected()){
    //     mqttReconnect();
    // }

    // client.loop();

    readPZEM();
    if (!controlChangeover()) {
      // displayLCD();
      sendData("");
    }

    delay(2000);
}
