# Builds the QNX native (aarch64le) sysinfo-poller C++ app using the QNX
# SDP 8.0 toolchain (q++ / qcc). Run after sourcing qnxsdp-env.sh:
#   source ~/qnx/sdp/qnx800/qnxsdp-env.sh
#   make -C cpp/qnx
#
# Output: sysinfo-poller-qnx (QNX aarch64le executable, dynamically linked).

CXX := q++
CC  := qcc
TARGET_FLAGS := -Vgcc_ntoaarch64le
COMMON_DIR := ../../common

CFLAGS := $(TARGET_FLAGS) -Wall -Wextra -O2 -I$(COMMON_DIR)
CXXFLAGS := $(CFLAGS)

BIN := sysinfo-poller-qnx

all: $(BIN)

$(BIN): main.o ws_client.o sysinfo_qnx.o
	$(CXX) $(TARGET_FLAGS) -o $@ $^ -lsocket

main.o: main.cpp $(COMMON_DIR)/ws_client.h $(COMMON_DIR)/sysinfo_qnx.h
	$(CXX) $(CXXFLAGS) -c main.cpp -o main.o

ws_client.o: $(COMMON_DIR)/ws_client.c $(COMMON_DIR)/ws_client.h
	$(CC) $(CFLAGS) -c $(COMMON_DIR)/ws_client.c -o ws_client.o

sysinfo_qnx.o: $(COMMON_DIR)/sysinfo_qnx.c $(COMMON_DIR)/sysinfo_qnx.h
	$(CC) $(CFLAGS) -c $(COMMON_DIR)/sysinfo_qnx.c -o sysinfo_qnx.o

clean:
	rm -f *.o $(BIN)

.PHONY: all clean
