"""Power a board on, flash a Zephyr build, read what it prints."""


def test_flash_and_console(bay, build_dir, expect):
    bay.get_driver("PowerProtocol").on()                # bayctl prepare: powered, attached to this host
    console = bay.get_driver("ConsoleProtocol")         # opened once its serial port is there
    bay.get_driver("WestFlashDriver").flash(build_dir)
    console.expect(expect, timeout=60)
