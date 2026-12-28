#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Modified 2026-12-27 by VA2CST: more patient USB reconnection for Windows,
# readable errors, and a read-only --check option. The update protocol itself
# is unchanged. Original: https://github.com/c0d3z3r0/aixun_t3x_updater

__title__       = "T3x Updater"
__description__ = "Update tool for AiXun T3x"
__author__      = "Michael Niewöhner"
__email__       = "foss@mniewoehner.de"
__license__     = 'GPL-2.0-or-later'
__copyright__   = 'Copyright (c) 2024 Michael Niewöhner'

import os
import sys
import serial
import time
import logging
from logging import debug, info, warning, error
from argparse import ArgumentParser
from serial.tools import list_ports

# --- VA2CST begin: built-in Modbus CRC-16, no crcmod module needed ---
def crc16_modbus(data):
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc
# --- VA2CST end ---

class T3XUpdater():
    def __init__(self):
        pass

    def get_port(self):
        ports = [p.device for p in list_ports.comports() if p.serial_number and p.serial_number.startswith(("JCID_T3","AIXUN_T320","JCID_T420D"))]
        if len(ports) > 1:
            error("Multiple T3x attached.")
            sys.exit(1)

        elif not ports:
            error("No T3x found.")
            sys.exit(1)

        return ports[0]

    def connect(self):
        self.ser = serial.Serial(self.get_port(), baudrate=115200, timeout=3)

    # --- VA2CST begin: patient reconnection after a USB reset ---
    def close(self):
        try:
            self.ser.close()
        except Exception:
            pass

    def reconnect(self, wanted, timeout=30):
        """Wait until the station is back on USB and answers `wanted`."""
        self.close()
        time.sleep(2)
        identity = b''
        end = time.time() + timeout
        while time.time() < end:
            try:
                self.connect()
                identity = self.get_identity()
                if identity == wanted:
                    return identity
            except (SystemExit, serial.serialutil.SerialException, OSError) as e:
                debug(f"Not ready yet: {e}")
            self.close()
            time.sleep(1)
        return identity
    # --- VA2CST end ---

    def transfer(self, data):
        debug(f"TX: {data[:32]}{'...' if len(data) > 32 else ''}")
        self.ser.write(data)

        # first read 1 byte to use timeout mechanism
        rx  = self.ser.read(1)
        # --- VA2CST begin: wait for the complete answer ---
        while rx:
            time.sleep(0.02)
            more = self.ser.read_all()
            if not more:
                break
            rx += more
        rx = rx.rstrip(b'\x00')
        # --- VA2CST end ---

        debug(f"RX: {rx}")
        return rx

    def get_identity(self):
        return self.transfer(b'JC_identity')

    def get_raw_version(self):
        return self.transfer(b'JC_version')

    def get_version(self):
        return self.get_raw_version()[-4:]

    def get_product(self):
        return self.get_raw_version().split(b'_')[2]

    def parse_update(self, file):
        self.file = open(file, 'rb')
        if self.file.read(4) == b'JCID':
            debug("Detected update file")
        else:
            error("Wrong firmware file. Update file required.")
            return (None, None,0)

        file_size = os.stat(file).st_size
        self.file.seek(0x60)
        fw_size = int.from_bytes(self.file.read(4), "big") + 0x100
        if file_size != fw_size:
            error(f"Bad firmware file size: Expected {fw_size} bytes but file is {file_size} bytes.")
            return (None, None, 0)


        self.file.seek(0x64)
        csum_file = int.from_bytes(self.file.read(2), "big")
        self.file.seek(0x100)
        csum_calc = crc16_modbus(self.file.read())
        if csum_calc != csum_file:
            error(f"Checksum mismatch: expected {csum_file:04X}, got {csum_calc:04X}")
            return (None, None, 0)

        self.file.seek(0x20)
        fw_product = self.file.read(16).rstrip(b'\xff').split(b'_')[-1]
        self.file.seek(0x40)
        fw_version = self.file.read(4)
        if fw_version == b'vers':
            self.file.seek(0x47)
            fw_version = self.file.read(4)

        info(f"Update: {fw_product.decode()} v{fw_version.decode()} ({file_size} bytes)")

        return (fw_product, fw_version, file_size)

    def enter_bootloader(self):
        identity = self.get_identity()
        if identity == b'JC_boot':
            return True

        elif identity == b'JC_User':
            info(f"Enter bootloader...")
            try:
                ack = self.transfer(self.get_raw_version())
            except serial.serialutil.SerialException:
                warning("Got serial.serialutil.SerialException: The soldering station probably entered bootloader. Let's try to reconnect...")
            else:
                if not ack == b'JC_reset':
                    warning("Got no reset ACK, let's try anyways...")

            # --- VA2CST begin ---
            info("Waiting for the station to come back on USB (up to 30 s)...")
            identity = self.reconnect(b'JC_boot')
            if identity == b'JC_boot':
                # Let Windows and the bootloader settle before sending data
                info("Update mode reached, waiting 15 s before sending...")
                time.sleep(15)
                return True
            # --- VA2CST end ---

        error(f"Could not enter bootloader. Identity: {identity!r}")
        return False

    def do_update(self, file):
        fw_product, fw_version, fw_size = self.parse_update(file)
        if not (fw_product and fw_version):
            return False

        self.connect()
        product = self.get_product()
        if not fw_product == product:
            error(f"Update product mismatch! fw={fw_product.decode()} vs. hw={product.decode()}")
            return False

        raw_version = self.get_raw_version()
        identity = self.get_identity()

        if not self.enter_bootloader():
            return False

        bl_version = self.get_version()
        info(f"BL version: v{bl_version.decode()}")

        bl_raw_version = self.get_raw_version()
        update_str = f'0x{fw_size:08x}{bl_raw_version[8:].decode()}'.encode()
        ack = self.transfer(update_str)
        if not ack == b'update_jcxx':
            error("No update start ack. Aborting.")
            return False

        # --- VA2CST: more time for each block, and start from a clean buffer ---
        self.ser.timeout = 10
        self.ser.reset_input_buffer()
        print("Send update...", end='')
        self.file.seek(0)
        for offset in range(0, fw_size, 2048):
            data = self.file.read(2048)
            if not data:
                break

            try:
                ack = self.transfer(data)
                if not ack == b'ack_jcxx':
                    # --- VA2CST: show what really happened ---
                    print(flush=True)
                    error(f"Update failed at byte {offset} of {fw_size}. Station answered: {ack!r}")
                    error("Unplug USB and mains power for 1 minute, then run --check before trying again.")
                    return False
            except serial.serialutil.SerialException:
                if offset == fw_size - 256:
                    print(flush=True)
                    warning("Got serial.serialutil.SerialException: The soldering station probably finished the update and restarted. Let's try to reconnect...")
                else:
                    print(flush=True)
                    error(f"USB connection lost at byte {offset} of {fw_size}.")
                    return False

            percent = int(offset*100/fw_size)
            print(f"{percent}%...", end='')
            sys.stdout.flush()

        print("100%")
        sys.stdout.flush()

        # --- VA2CST begin ---
        info("Waiting for the station to restart (up to 30 s)...")
        identity = self.reconnect(b'JC_User')
        version = self.get_version() if identity == b'JC_User' else b''
        # --- VA2CST end ---
        if not (identity == b'JC_User' and version == fw_version):
            error(f"Could not confirm the update. Identity: {identity!r}, version: {version!r}")
            return False

        info(f"Update successful! Installed FW version {fw_version.decode()}")

        return True


def main():
    argp = ArgumentParser("T3x Updater")
    argp.add_argument('file', nargs='?', help='Update binary')
    argp.add_argument('--check', action='store_true', help='Only show the station state, write nothing')
    argp.add_argument('--debug', '-d', action='store_true', help='Enable debug output')
    args = argp.parse_args()

    loglevel = logging.DEBUG if args.debug else logging.INFO
    logging.basicConfig(level=loglevel, format='%(levelname)s: %(message)s')

    t3xupdate = T3XUpdater()

    # --- VA2CST begin: read-only check ---
    if args.check:
        t3xupdate.connect()
        info(f"Port:     {t3xupdate.ser.port}")
        info(f"Identity: {t3xupdate.get_identity()!r}  (JC_User = normal, JC_boot = update mode)")
        info(f"Version:  {t3xupdate.get_raw_version()!r}")
        info("Tool:     VA2CST revision 3")
        return
    if not args.file:
        argp.error("a firmware file is required (or use --check)")
    # --- VA2CST end ---

    if not t3xupdate.do_update(args.file):
        sys.exit(1)


if __name__ == '__main__':
    main()

