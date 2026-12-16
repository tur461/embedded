#include <ESP8266WiFi.h>
#include <PubSubClient.h>
#include <LiquidCrystal.h>
#include <SoftwareSerial.h>

#define RELAY_S1 16
#define RELAY_S2 14

LiquidCrystal lcd(5,4,0,2,12,13);

SoftwareSerial pzem(13,15);

const char* ssid="YOUR_WIFI";
const char* password="YOUR_PASS";
const char* mqtt_server="192.168.1.10";

WiFiClient espClient;
PubSubClient client(espClient);

float voltage;
float current;
float power;
float energy;

float threshold_s1=5.0;
float threshold_s2=8.0;

bool usingS1=true;

void setup_wifi(){
    WiFi.begin(ssid,password);
    while(WiFi.status()!=WL_CONNECTED){
        delay(500);
    }
}

void mqttReconnect(){
    while(!client.connected()){
        client.connect("power-node");
    }
}

void readPZEM(){
    byte request[]={0xB0,0xC0,0xA8,0x01,0x01,0x00,0x1A};
    pzem.write(request,7);

    delay(200);

    if(pzem.available()){
        byte resp[7];
        pzem.readBytes(resp,7);

        voltage=(resp[1]*256+resp[2])/10.0;
    }
}

void controlChangeover(){

    float units=energy;

    if(usingS1 && units>threshold_s1){
        digitalWrite(RELAY_S1,LOW);
        digitalWrite(RELAY_S2,HIGH);
        usingS1=false;
    }

    if(!usingS1 && units>threshold_s2){
        Serial.println("High usage alert");
    }
}

void displayLCD(){

    lcd.clear();

    lcd.setCursor(0,0);
    lcd.print("V:");
    lcd.print(voltage);

    lcd.setCursor(0,1);
    lcd.print("P:");
    lcd.print(power);
}

void sendData(){

    String payload="{";
    payload+="\"voltage\":"+String(voltage)+",";
    payload+="\"current\":"+String(current)+",";
    payload+="\"power\":"+String(power)+",";
    payload+="\"energy\":"+String(energy);
    payload+="}";

    client.publish("power/node1",payload.c_str());
}

void setup(){

    Serial.begin(115200);
    pzem.begin(9600);

    pinMode(RELAY_S1,OUTPUT);
    pinMode(RELAY_S2,OUTPUT);

    lcd.begin(16,2);

    setup_wifi();

    client.setServer(mqtt_server,1883);
}

void loop(){

    if(!client.connected()){
        mqttReconnect();
    }

    client.loop();

    readPZEM();
    controlChangeover();
    displayLCD();
    sendData();

    delay(2000);
}
