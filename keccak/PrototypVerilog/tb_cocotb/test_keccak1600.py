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

# Wysyłanie wiadomości, z możliwością dodania losowych danych w paddingu i prawdopodobieństwa powstania opóźnienia pomiędzy wiadomościami
async def send_message(dut, msg: bytes, out_words: int, mode128: bool, 
    add_junk: bool = False, p_gap: float = 0.0):
    # Wysłanie headera
    header = out_words | (int(mode128) << 16)
    await axis_send(dut, header, last=(len(msg) == 0))
    #Podział i wysyłanie wiadomości
    chunks = [msg[i:i+8] for i in range (0, len(msg), 8)]
    for i, chunk in enumerate(chunks):
        if random.random() < p_gap:                             
            await ClockCycles(dut.aclk, random.randint(1, 3))  
        # Logika wysyłania losowych danych w paddingu
        if add_junk:
            pad = random.randbytes(8-len(chunk))
        else :
            pad = b"" # Pusty ciąg bajtów
        await axis_send(dut,
                        data=int.from_bytes(chunk+pad,"little"),
                        keep=(1 << len(chunk)) - 1,  # Obliczanie keep, dla 2 bajtów 0x03, dla 8 0xFF
                        last=(i == len(chunks) - 1))

# Odebranie z dodanym wymuszonym oczekiwaniem oraz przerwami
async def recive(dut, delay: int = 0, p_gap: float = 0.0) -> list[int]:
    dut.m_axis_tready.value = 0
    if delay > 0:
        while True:                             
            await RisingEdge(dut.aclk)
            await ReadOnly()
            if dut.m_axis_tvalid.value == 1:
                break
        await ClockCycles(dut.aclk, delay)        
    words = []
    while True:
        ready = random.random() >= p_gap           
        dut.m_axis_tready.value = int(ready)
        await ReadOnly()
        done = False
        if ready and dut.m_axis_tvalid.value == 1:
            words.append(int(dut.m_axis_tdata.value))
            done = dut.m_axis_tlast.value == 1
        await RisingEdge(dut.aclk)
        if done:
            break
    dut.m_axis_tready.value = 0
    return words

# Sprawdzenie poprawności modułu na jednej losowej wiadomości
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

# Test z losowymi danymi, sprawdzający ogólną poprawność algorytmu
@cocotb.test()
async def test_random_messages (dut):
    cocotb.start_soon(Clock(dut.aclk, 10, "ns").start())
    await reset(dut)

    n = int(os.environ.get("N_RANDOM", 1000))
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

# Test wysyłania wiadomości o pełnych i niepełnych długościach (sprawdzenie tkeep)
@cocotb.test()
async def test_border_lenghts(dut):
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

# Test wysyłania wiadomości z losowymi danymi w paddingu
@cocotb.test()
async def test_random_data_in_padding(dut):
    cocotb.start_soon(Clock(dut.aclk, 10, "ns").start())
    await reset(dut)

    n = int(os.environ.get("N_RANDOM", 1000))
    for i in range(n):
        mode128   = random.choice([False, True])
        msg_len   = random.randint(0, 3 * 168)     
        out_words = random.randint(1, 50)          
        msg       = random.randbytes(msg_len)

        await send_message(dut, msg, out_words, mode128, True)
        got = await recive(dut)

        expected = to_words(golden(msg, out_words * 8, mode128))
        assert got == expected, (
            f"Iteracja {i}: mode128={mode128}, len={msg_len}, out_words={out_words}\n"
            f" got: {[hex(w) for w in got]}\n exp: {[hex(w) for w in expected]}")

# Test z pustą ostatnią wiadomością (dopuszczalne w AXI)
@cocotb.test()
async def test_last_message_null(dut):
    cocotb.start_soon(Clock(dut.aclk, 10, "ns").start())
    await reset(dut)

    for mode128 in (False, True):
        R = 168 if mode128 else 136
        for msg_len in (0, 16, R - 8, R):
            out_words = 4
            msg = random.randbytes(msg_len)

            await axis_send(dut, out_words | (int(mode128) << 16))       # nagłówek, bez tlast
            for w in to_words(msg):
                await axis_send(dut, w)                                 
            await axis_send(dut, random.getrandbits(64), keep=0x00, last=1)   # ostatnie puste słowo z tlast
            got = await recive(dut)

            expected = to_words(golden(msg, out_words * 8, mode128)) #
            assert got == expected, (
                f"mode128={mode128}, delay={delay}\n"
                f" got: {[hex(w) for w in got]}\n exp: {[hex(w) for w in expected]}")

# Test czy działa poprawnie handshake po stronie modułu, gdy wysyła dane na wyjściu
@cocotb.test()
async def test_late_ready(dut):
    cocotb.start_soon(Clock(dut.aclk, 10, "ns").start())
    await reset(dut)

    for mode128 in (False, True):
        for delay in (1, 2, 100):
            out_words = 30
            msg       = random.randbytes(34)

            await send_message(dut,msg,out_words,mode128)
            got = await recive(dut, delay)

            expected = to_words(golden(msg, out_words * 8, mode128)) #
            assert got == expected, (
                f"mode128={mode128}, delay={delay}\n"
                f" got: {[hex(w) for w in got]}\n exp: {[hex(w) for w in expected]}")

# Test z innymi wiadomościami w kolejce
@cocotb.test()
async def test_messages_in_queue(dut):
    cocotb.start_soon(Clock(dut.aclk, 10, "ns").start())
    await reset(dut)

    queue = []

    async def sender():
        for msg, out_words, mode128 in queue:
            await send_message(dut, msg, out_words, mode128)

    # Losowanie 50 wiadomości
    for _ in range(50):
        mode128   = random.choice([False, True])
        msg       = random.randbytes(random.randint(0, 3 * 168))
        out_words = random.randint(1, 50)
        queue.append((msg, out_words, mode128))

    # Wysłanie wszystkich słów jedno po drugim
    send_task = cocotb.start_soon(sender())

    # Sprawdzenie wyników
    for i, (msg, out_words, mode128) in enumerate(queue): # Pętla zwraca numer elementu i jego samego
        got = await recive(dut)

        expected = to_words(golden(msg, out_words * 8, mode128))
        assert got == expected, (
            f"Wiadomość {i}: mode128={mode128}, len={len(msg)}, out_words={out_words}\n"
            f" got: {[hex(w) for w in got]}\n exp: {[hex(w) for w in expected]}")

    await send_task

# Test z długością wyjścia równą zero
@cocotb.test()
async def test_out_len_zero(dut):
    cocotb.start_soon(Clock(dut.aclk, 10, "ns").start())
    await reset(dut)

    for mode128 in (False, True):
        R = 168 if mode128 else 136
        for msg_len in (0, 34, R - 1, R, R + 1):
            out_words = 0        
            msg       = random.randbytes(msg_len)

            await send_message(dut,msg,out_words,mode128)
            dut.m_axis_tready.value = 1
            for _ in range(100):
                await RisingEdge(dut.aclk)
                await ReadOnly()
                assert dut.m_axis_tvalid.value == 0, f"mode128={mode128}, len={msg_len}: Moduł wysyła dane przy zadanej zerowej długości wyjścia"
            assert dut.s_axis_tready.value == 1, f"mode128={mode128}, len={msg_len}: moduł nie wrócił do IDLE"
            await RisingEdge(dut.aclk)

    msg = random.randbytes(34)
    out_words = 4
    mode128  = False

    # Sprawdzenie czy moduł się nie zawiesił
    await send_message(dut, msg, out_words, mode128)
    got = await recive(dut)

    expected = to_words(golden(msg,out_words*8,mode128))
    assert got == expected, f"\n Otrzymano | Oczekiwano : {[hex(w) for w in got]} | {[hex(w) for w in expected]} \n"

# Test z przerywaniem nadawanie i odbieraniem
@cocotb.test()
async def test_random_breaks_in_streams(dut):
    cocotb.start_soon(Clock(dut.aclk, 10, "ns").start())
    await reset(dut)

    n = int(os.environ.get("N_RANDOM_BREAKS", 100))
    for p in (0.1, 0.5, 0.9):
        for i in range(n):
            mode128   = random.choice([False, True])
            msg_len   = random.randint(0, 3 * 168)     
            out_words = random.randint(1, 50)          
            msg       = random.randbytes(msg_len)

            await send_message(dut, msg, out_words, mode128, False, p)
            got = await recive(dut, 0, p)

            expected = to_words(golden(msg, out_words * 8, mode128))
            assert got == expected, (
                f"Iteracja {i}: mode128={mode128}, len={msg_len}, out_words={out_words}\n"
                f" got: {[hex(w) for w in got]}\n exp: {[hex(w) for w in expected]}")
        