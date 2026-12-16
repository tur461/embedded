# Builds the Xen dom0 (plain aarch64 Linux) sysinfo-poller C++ app using the
# aarch64-linux-gnu cross toolchain already present on the build machine
# (same one used to cross-compile the Linux kernel).
#
#   make -C cpp/linux
#
# Output: sysinfo-poller-linux (aarch64 Linux executable, dynamically linked
# against glibc - matches our existing linux/custom rootfs's libc).

CXX := aarch64-linux-gnu-g++
CC  := aarch64-linux-gnu-gcc
COMMON_DIR := ../../common

CFLAGS := -Wall -Wextra -O2 -I$(COMMON_DIR)
CXXFLAGS := $(CFLAGS) -std=c++17

BIN := sysinfo-poller-linux

all: $(BIN)

$(BIN): main.o ws_client.o
	$(CXX) -o $@ $^

main.o: main.cpp $(COMMON_DIR)/ws_client.h
	$(CXX) $(CXXFLAGS) -c main.cpp -o main.o

ws_client.o: $(COMMON_DIR)/ws_client.c $(COMMON_DIR)/ws_client.h
	$(CC) $(CFLAGS) -c $(COMMON_DIR)/ws_client.c -o ws_client.o

clean:
	rm -f *.o $(BIN)

.PHONY: all clean
