CXX=g++
ifeq ($(shell uname -m),aarch64)
CC=x86_64-linux-gnu-$(CXX)
else
CC=$(CXX)
endif
CXXFLAGS=-O2 -Wall
LDFLAGS=-L. -Wl,-rpath=.
LDLIBS=-ljtag_atlantic -ljtag_client

all:
	$(CC) is2202-run.c -o is2202-run $(LDLIBS) $(LDFLAGS)
	$(CC) is2202-upload.c -o is2202-upload $(LDLIBS) $(LDFLAGS)
	$(CC) is2202-download.c -o is2202-download $(LDLIBS) $(LDFLAGS)

clean:
	rm -f is2202-run is2202-upload is2202-download
