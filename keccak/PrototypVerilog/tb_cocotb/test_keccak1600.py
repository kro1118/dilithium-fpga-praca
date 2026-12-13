import cocotb
import os
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, ReadOnly, ClockCycles
import hashlib
import random

def golden(msg: bytes, out_bytes: int, mode128: bool) -> bytes:
    h = hashlib.shake_128(msg) if mode128 else hashlib.shake_256(msg)
    return h.digest(out_bytes)

def to_words(data: bytes) -> list[int]:
    return [int.from_bytes(data[i:i+8], "little") for i in range(0, len(data), 8)]

# Funkcja resetu
async def reset(dut):
    dut.aresetn.value       = 0
    dut.s_axis_tvalid.value = 0
    dut.s_axis_tlast.value  = 0
    dut.s_axis_tkeep.value  = 0
    dut.s_axis_tdata.value  = 0
    dut.m_axis_tready.value = 0
    await ClockCycles(dut.aclk, 5)
    dut.aresetn.value = 1
    await RisingEdge(dut.aclk)

# Wysłanie jednego słowa
async def axis_send(dut, data, keep=0xFF, last=0):
    dut.s_axis_tdata.value  = data
    dut.s_axis_tkeep.value  = keep
    dut.s_axis_tlast.value  = last
    dut.s_axis_tvalid.value = 1
    while True:
        await ReadOnly()
        accepted = dut.s_axis_tready.value == 1
        await RisingEdge(dut.aclk)
        if accepted:
            break
    dut.s_axis_tvalid.value = 0

# Prosta wiadomość
async def send_message(dut, msg: bytes, out_words: int, mode128: bool):
    # Wysłanie headera
    header = out_words | (int(mode128) << 16)
    await axis_send(dut, header, last=(len(msg) == 0))
    #Podział i wysyłanie wiadomości
    chunks = [msg[i:i+8] for i in range (0, len(msg), 8)]
    for i, chunk in enumerate(chunks):
        await axis_send(dut,
                        data=int.from_bytes(chunk,"little"),
                        keep=(1 << len(chunk)) - 1,  # Obliczanie keep, dla 2 bajtów 0x03, dla 8 0xFF
                        last=(i == len(chunks) - 1))

# Proste odebranie
async def recive(dut) -> list[int]:
    dut.m_axis_tready.value = 1
    words = []
    while True:
        await ReadOnly()
        if dut.m_axis_tvalid.value == 1:
            words.append(int(dut.m_axis_tdata.value))
            if dut.m_axis_tlast.value == 1:
                break
        await RisingEdge(dut.aclk)
    await RisingEdge(dut.aclk)
    dut.m_axis_tready.value = 0
    return words

@cocotb.test()
async def test_simple(dut):
    cocotb.start_soon(Clock(dut.aclk, 10, "ns").start())
    await reset(dut)

    msg = random.randbytes(34)
    out_words = 4
    mode128  = False

    await send_message(dut, msg, out_words, mode128)
    got = await recive(dut)

    expected = to_words(golden(msg,out_words*8,mode128))
    assert got == expected, f"\n Otrzymano | Oczekiwano : {[hex(w) for w in got]} | {[hex(w) for w in expected]} \n"


@cocotb.test()
async def test_random(dut):
    cocotb.start_soon(Clock(dut.aclk, 10, "ns").start())
    await reset(dut)

    n = int(os.environ.get("N_RANDOM", 60))
    for i in range(n):
        mode128   = random.choice([False, True])
        msg_len   = random.randint(0, 3 * 168)     
        out_words = random.randint(1, 50)          
        msg       = random.randbytes(msg_len)

        await send_message(dut, msg, out_words, mode128)
        got = await recive(dut)

        expected = to_words(golden(msg, out_words * 8, mode128))
        assert got == expected, (
            f"Iteracja {i}: mode128={mode128}, len={msg_len}, out_words={out_words}\n"
            f" got: {[hex(w) for w in got]}\n exp: {[hex(w) for w in expected]}")

@cocotb.test()
async def test_lenghts(dut):
    cocotb.start_soon(Clock(dut.aclk,10,"ns").start())
    await reset(dut)

    for mode128 in (False, True):
        R = 168 if mode128 else 136
        lenghts = [0,1,7,8,9,
                R-9, R-8, R-1, R, R+1,
                2*R-1, 2*R, 2*R+1]
        for i in range(len(lenghts)):
            msg_len   = lenghts[i] 
            out_words = 4          
            msg       = random.randbytes(msg_len)

            await send_message(dut, msg, out_words, mode128)
            got = await recive(dut)

            expected = to_words(golden(msg, out_words * 8, mode128))
            assert got == expected, (
                f"Iteracja {i}: mode128={mode128}, len={msg_len}, out_words={out_words}\n"
                f" got: {[hex(w) for w in got]}\n exp: {[hex(w) for w in expected]}")

