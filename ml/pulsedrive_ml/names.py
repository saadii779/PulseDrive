"""Parameter names, identical to the app's ObdParameter names (lib/models/obd.dart)."""

PID_NAMES: dict[int, str] = {
    0x0C: "rpm",
    0x0D: "speed",
    0x04: "load",
    0x11: "throttle",
    0x05: "coolant",
    0x06: "shortTrim",
    0x07: "longTrim",
    0x10: "maf",
    0x0B: "map",
    0x0F: "intake",
    0x45: "relativeThrottle",
    0x4C: "commandedThrottle",
    -1: "batteryVoltage",
    0x03: "fuelSystem",
    0x46: "ambient",
    0x2F: "fuelLevel",
    0x42: "moduleVoltage",
}

NAME_PIDS: dict[str, int] = {name: pid for pid, name in PID_NAMES.items()}


def pid_name(text: str) -> str | None:
    """'0C', '0x0C', '12', 'ATRV' or a name like 'rpm' to the parameter name."""
    value = str(text).strip()
    if value in NAME_PIDS:
        return value
    if value.upper() == "ATRV":
        return "batteryVoltage"
    try:
        pid = int(value, 16)
    except ValueError:
        return None
    return PID_NAMES.get(pid)
