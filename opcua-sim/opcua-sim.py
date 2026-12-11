"""Demo OPC UA server that simulates a simple heater.

Serves the five nodes the "OPC UA Demo IOC" tutorial expects, in namespace 2,
with no security and anonymous login:

    NodeId                  Type     Access       Meaning
    ns=2;s=Demo.Temperature Double   read         measured temperature, degC
    ns=2;s=Demo.Setpoint    Double   read, write  temperature setpoint, degC
    ns=2;s=Demo.HeaterOn    Boolean  read, write  heater on (true) or off
    ns=2;s=Demo.Status      Int32    read         0 Off, 1 Heating, 2 At setpoint
    ns=2;s=Demo.Heartbeat   UInt32   read         +1 every second

When the heater is on, the temperature moves towards the setpoint (never below
ambient); when off, it cools back to ambient. Status 3 (Fault) is never set.
The model updates Temperature and Status 10 times a second.

asyncua does not publish the server diagnostics summary, so the sim copies its
session and subscription counts into those standard nodes (i=2277, 2278, 2285,
2286) at the same rate, for the IOC's opcuaServerStats.template.

This is throwaway demo code for checking that the IOC can talk to an OPC UA
server, not a model of real hardware.

Run it (listens on all interfaces, port 4840):

    uv run opcua-sim.py
    uv run opcua-sim.py --port 4841
"""

import argparse
import asyncio
import logging

from asyncua import Server, ua
from asyncua.server.internal_session import InternalSession

AMBIENT = 20.0  # degC, starting and resting temperature
SETPOINT = 50.0  # degC, initial setpoint
APPROACH = 0.1  # fraction of the gap to the target closed each second
RATE = 10  # model updates per second (Hz)
AT_SETPOINT_BAND = 0.5  # degC, how close counts as "At setpoint"

# Values of Demo.Status, matching the IOC's mbbi record
OFF, HEATING, AT_SETPOINT = 0, 1, 2

log = logging.getLogger("opcua-sim")


class Diagnostics:
    """Publishes session and subscription counts in the diagnostics summary.

    asyncua keeps these counts only in private attributes, which may change
    between asyncua versions. Counts are sampled at the model rate, so a session
    or subscription that lives for less than one update can be missed.
    """

    def __init__(self, server: Server) -> None:
        self.server = server
        self.subscriptions = server.iserver.subscription_service.subscriptions
        self.first_session = InternalSession._counter  # sessions created so far
        self.seen_subscriptions: set[int] = set()
        summary = "Server_ServerDiagnostics_ServerDiagnosticsSummary"
        self.nodes = {
            name: server.get_node(getattr(ua.ObjectIds, f"{summary}_{name}"))
            for name in (
                "CurrentSessionCount",
                "CumulatedSessionCount",
                "CurrentSubscriptionCount",
                "CumulatedSubscriptionCount",
            )
        }

    async def update(self) -> None:
        self.seen_subscriptions.update(self.subscriptions)
        counts = {
            "CurrentSessionCount": InternalSession._current_connections,
            "CumulatedSessionCount": InternalSession._counter - self.first_session,
            "CurrentSubscriptionCount": len(self.subscriptions),
            "CumulatedSubscriptionCount": len(self.seen_subscriptions),
        }
        for name, count in counts.items():
            await self.nodes[name].write_value(count, ua.VariantType.UInt32)


async def main(port: int) -> None:
    server = Server()
    await server.init()
    server.set_endpoint(f"opc.tcp://0.0.0.0:{port}")
    server.set_server_name("OPC UA demo heater simulation")
    server.set_security_policy([ua.SecurityPolicyType.NoSecurity])

    # The first namespace a server registers gets index 2 (0 is the OPC UA
    # standard namespace, 1 the server's own), which is what the IOC expects.
    ns = await server.register_namespace("urn:epics4nasa:opcua-sim")
    demo = await server.nodes.objects.add_object(ns, "Demo")

    async def add(name: str, value: object, vtype: ua.VariantType, writable=False):
        node = await demo.add_variable(
            ua.NodeId(f"Demo.{name}", ns), name, value, varianttype=vtype
        )
        if writable:
            await node.set_writable()
        return node

    temperature = await add("Temperature", AMBIENT, ua.VariantType.Double)
    setpoint = await add("Setpoint", SETPOINT, ua.VariantType.Double, writable=True)
    heater_on = await add("HeaterOn", False, ua.VariantType.Boolean, writable=True)
    status = await add("Status", OFF, ua.VariantType.Int32)
    heartbeat = await add("Heartbeat", 0, ua.VariantType.UInt32)

    async with server:
        diagnostics = Diagnostics(server)
        log.info("Serving on opc.tcp://0.0.0.0:%d (namespace index %d)", port, ns)
        # Same heating speed as APPROACH per second, split over RATE steps
        step = 1 - (1 - APPROACH) ** (1 / RATE)
        temp, tick, last_inputs = AMBIENT, 0, None
        while True:
            await asyncio.sleep(1 / RATE)
            tick += 1

            # Read the values clients (the IOC) may have written
            sp = await setpoint.read_value()
            on = await heater_on.read_value()
            if (sp, on) != last_inputs:
                log.info("Setpoint=%.1f HeaterOn=%s", sp, on)
                last_inputs = (sp, on)

            # Simple heater model
            target = max(sp, AMBIENT) if on else AMBIENT
            temp += (target - temp) * step
            if not on:
                state = OFF
            elif abs(temp - sp) <= AT_SETPOINT_BAND:
                state = AT_SETPOINT
            else:
                state = HEATING

            await temperature.write_value(temp, ua.VariantType.Double)
            await status.write_value(state, ua.VariantType.Int32)
            if tick % RATE == 0:  # Heartbeat stays at +1 per second
                await heartbeat.write_value(tick // RATE, ua.VariantType.UInt32)
            await diagnostics.update()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--port", type=int, default=4840, help="TCP port (4840)")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s")
    # asyncua logs a lot at INFO; keep only its warnings
    logging.getLogger("asyncua").setLevel(logging.WARNING)
    try:
        asyncio.run(main(args.port))
    except KeyboardInterrupt:
        pass
