# Home Assistant

The Home Assistant workload uses host networking on `192.168.178.10`. Shelly
devices can be isolated on VLAN 20 (`192.168.20.0/24`) while Home Assistant
continues to control them directly.

## Theme and dashboard

[`manifests/frontend.yaml`](manifests/frontend.yaml) adds the
`/config/integrations/frontend.yaml` package and the `Zuhause` YAML dashboard
(`/dashboard-zuhause`; views Übersicht, Räume, Energie, System). The package
sets the Catppuccin theme (installed through Home Assistant's built-in
Marketplace) as the server default on every start (Latte in
light mode, Mocha in dark mode). A theme picked in a browser's profile
overrides that default, so set it back to the backend-selected theme there.

The dashboard is read-only in the UI. Edit the `home-assistant-dashboards`
ConfigMap; the directory mount picks up changes without a restart. Changes to
the package need a Home Assistant restart. Before adding a card, check that its
entities exist in the entity registry. Area cards only offer light and shutter
controls, because an area-wide switch control would also cut power to the
fridge and the servers.

The `zaehlerecke.yaml` package (ConfigMap `home-assistant-zaehlerecke-config`)
derives today's gas (m³) and water (L) consumption from the Zählerecke ESPHome
meter readings with `utility_meter` and rounding template sensors. The start
view shows gas and water in their own sections next to Strom: today's use as a
heading badge and the flow with a 24 h trend.

## Sungrow inverter

The Sungrow SH5.0RT-V112 and its battery come in through the `Sungrow Modbus`
integration (`sungrow_modbus`), installed from
[mkaiser/Sungrow-SHx-Inverter-Modbus-Home-Assistant](https://github.com/mkaiser/Sungrow-SHx-Inverter-Modbus-Home-Assistant)
through the built-in Marketplace and set up in the UI, so neither lives in this
repo. It talks Modbus TCP to the inverter's own LAN port. It replaced the
`modbus_sungrow.yaml` YAML package: setup first took over the package's entity
ids, then the entry's *Entity IDs* option moved them to device-scoped ids
(`sensor.sh5_0rt_v112_*`, battery cells under `sensor.sbr096_*`). History and
long-term statistics moved with them. The integration's own dashboard
(strategy `custom:sungrow-modbus`) replaces the package's Photovoltaik
dashboard at `/dashboard-sungrow`. Only one Modbus client may poll the
inverter, so don't add the YAML package back while the integration is set up.

## Office light

The office lamp (`light.licht_4`, Tuya via localtuya) is wired behind a Shelly
1PM Mini Gen3 (`light-office`, `192.168.20.177`). Cutting its power would drop
the lamp off the WLAN, so the relay stays on: the Shelly input is `detached`,
`initial_state` is `on`, and `auto_on` switches the relay back on after 1 s.
These settings live on the device, not in this repo. The `office_light.yaml`
package (ConfigMap `home-assistant-office-light-config`) toggles the lamp on
every flip of the wall switch (`binary_sensor.light_office_buro_lichtschalter`).
The wall switch does nothing while Home Assistant is down.

## Ventilation via Alexa

The Wolf CWL's Stufe is the ESPHome select `select.dachboden_luftung_stufe`
(device repo `esphome-lueftung`). The Alexa integration can't control select
entities, so `alexa.yaml` wraps it as the template fan `fan.luftung`
("Lüftung") with three speeds: Stufe 1/2/3 = 33/66/100 %, off = Stufe 0
(Feuchteschutz, still a minimal airflow). On without a speed starts Stufe 1.
Alexa sends "Stufe 2" as 2 %, so 1-3 % select that Stufe directly. Examples:
"Alexa, schalte die Lüftung aus", "Alexa, stelle die Lüftung auf Stufe 3",
"Alexa, stelle die Lüftung auf 100 Prozent", "Alexa, erhöhe die Lüftung".

## Waste collection (Müllabfuhr)

`calendar.mullabfuhr` comes from
[Waste Collection Schedule](https://github.com/mampfes/hacs_waste_collection_schedule)
(Marketplace, source *Abfallwirtschaftsbetrieb Emsland*), which fetches the
dates from the AWB portal. The address is set in the UI and not stored in this
repo. The dashboard uses the cards that ship with the integration.

The `muellabfuhr.yaml` package (ConfigMap `home-assistant-muellabfuhr-config`)
checks the calendar every day at 18:00 local time. If there is a pickup the
next day, `script.muellabfuhr_alexa_melden` sends it to Alexa as a notification
through the Proactive Events API. It uses the message alert schema, where only
the sender name is free text, so the sender names the bins ("Müllabfuhr: morgen
Restmüll"). Amazon's own trash collection schema has no type for Restmüll and
reads it as "Deponie". If Amazon does not accept the event, the reminder goes to
the phone instead.

The notification needs its own private skill, because Amazon allows proactive
events only in custom skills. Set it up once with
[`provision-notification-skill.sh`](../../../infrastructure/opentofu/home-assistant-alexa/ask/provision-notification-skill.sh)
after `ask configure`, then allow notifications for the skill in the Alexa app.
The script writes the credentials to the `alexa-notify` Secret. The skill only
sends notifications and has no voice backend, so opening it by voice fails.

To test, run `script.muellabfuhr_alexa_melden` with `datum` set to a pickup day.

`script.abfallkalender_ansagen` reads out the pickups for today and the next 7
days on the Echo that heard the latest voice command. Alexa sees it as the scene
"Abfallkalender". A routine in the Alexa app, with "Abfallkalender" as the
phrase and that scene as the action, starts it.

## Shelly VLAN 20 migration

[`scripts/migrate_shelly_wifi.py`](scripts/migrate_shelly_wifi.py) discovers
the Shelly config entries through the Home Assistant API, preserves each
device's current WLAN as its fallback, switches its primary WLAN to VLAN 20,
and verifies the device's MAC address at a DHCP address in the target subnet.
It then:

1. makes the VLAN WLAN primary and removes the fallback;
2. sets every Gen1 CoIoT peer to `192.168.178.10:5683`;
3. disables Shelly Cloud;
4. configures PTB NTP;
5. updates the Home Assistant config-entry address through its supported API;
6. enables a shared device administration password and completes Home
   Assistant's reauthentication flow.

It does not edit Home Assistant's `.storage` files. The script supports Gen1
Basic authentication and the Gen2+ Shelly/RFC 7616 digest flow.

### Network prerequisites

Create the target WLAN as a 2.4 GHz, **WPA2-Personal-only** SSID backed by VLAN
20 and DHCP. Avoid WPA2/WPA3 transition mode and make PMF optional rather than
required; some Shelly models or firmware versions reject the enhanced modes.
Keep the existing Shelly WLAN enabled throughout the migration. The
script asks securely for its password so it can be retained as a per-device
fallback; unselected devices are not interrupted.

Place these stateful UniFi rules above the VLAN 20 deny rules:

| Direction | Action | Protocol | Source | Destination | Port |
| --- | --- | --- | --- | --- | --- |
| VLAN 20 to External | Allow | UDP | `192.168.20.0/24` | `192.53.103.103`, `192.53.103.108` | `123` |
| VLAN 20 to Internal | Allow | UDP | `192.168.20.0/24` | `192.168.178.10` | `5683` |
| Main LAN to VLAN 20 | Allow | TCP | trusted main LAN | `192.168.20.0/24` | `80`, `443` |

The first rule allows only PTB time synchronization. The second is required for
Gen1 CoIoT push updates. The third lets Home Assistant and the migration
workstation initiate local API connections. Stateful return traffic must be
allowed; VLAN 20 does not otherwise need access to the main LAN or internet.

The migration workstation must be able to reach `192.168.20.0/24`. If the main
LAN rule is narrowed to only Home Assistant, temporarily include the
workstation while running this script.

### Preparation

Use Python 3.10+ (standard library only; no packages to install) and create a Home Assistant administrator long-lived access
token under the user profile's Security page. The token, WLAN password, and
Shelly password are read with secure prompts and are not placed on the command
line or written to the checkpoint file. Home Assistant stores the Shelly
credentials in its config-entry storage after reauthentication.

Set `HOME_ASSISTANT_URL` to the externally reachable Home Assistant base URL,
or pass it with `--home-assistant-url`. HTTPS certificates are verified for
Home Assistant (only the Shelly devices' self-signed certificates are
tolerated), so use the public hostname rather than an IP address. Reauthentication
flow discovery uses the local WebSocket endpoint
`ws://192.168.178.10:8123/api/websocket` by default. Override it with
`--home-assistant-websocket-url` if the Home Assistant address changes.

Run an audit first:

```bash
cd k8s/apps/home-assistant
export HOME_ASSISTANT_URL="https://homeassistant.<your-domain>"
./scripts/migrate_shelly_wifi.py audit
```

Wake battery-powered Shellys immediately before auditing or migrating them.
Unavailable devices are skipped, not modified.

### Migrate

By default every device change asks for confirmation; pass `--yes` to skip the
prompts. Preview a batch without changing anything:

```bash
./scripts/migrate_shelly_wifi.py migrate --batch-size 5 --dry-run
```

Migrate at most five devices:

```bash
./scripts/migrate_shelly_wifi.py migrate --batch-size 5
```

For every selected device, the script reads the current SSID, installs that
SSID as the fallback, changes the primary WLAN to the VLAN SSID, and scans
`192.168.20.0/24` for the same MAC address. The old SSID remains enabled and
unselected devices remain online. Completed entry IDs are recorded locally and
skipped on later runs.

Select devices by Home Assistant title (wildcards are accepted), for example:

```bash
./scripts/migrate_shelly_wifi.py migrate --device-title 'tempsensor' --batch-size 1
./scripts/migrate_shelly_wifi.py migrate --device-title 'Shelly Plug*' --batch-size 5
```

The default non-secret checkpoint is
`~/.local/state/shelly-vlan-migration/state.json` (override with
`--state-path`). Re-running `migrate` uses
the VLAN address for a device whose prior run reached discovery but did not
finish.

### Password-only operation and verification

Protect devices without moving their WLAN:

```bash
./scripts/migrate_shelly_wifi.py protect --batch-size 5
```

`protect` updates Home Assistant immediately. If Home Assistant cannot accept
newly enabled credentials, the script removes only the authentication that it
enabled in that run. Authentication that already existed is never removed by
that failure path.

Verify connectivity and the shared password after migration:

```bash
./scripts/migrate_shelly_wifi.py verify
```

### Recovery

If a device is not discovered on VLAN 20, its old WLAN fallback is deliberately
left enabled, so it should remain reachable or reconnect to the old network.
After correcting the target WLAN, rerun `migrate`. To explicitly restore the
old WLAN as primary and remove the fallback configuration:

```bash
./scripts/migrate_shelly_wifi.py rollback-staged
```

If a run failed after discovery, leave main-to-VLAN TCP `80/443` open and run
`migrate` again with the same shared password and target WLAN. The checkpoint
lets the script resume from the device's new DHCP address without repeating the
WLAN handoff. Do not delete a checkpoint until every affected device is either
complete or recovered.

If a device reached the target WLAN before its checkpoint was updated, the
script scans VLAN 20 and recovers it by its checkpointed MAC address. It adopts
the device only after confirming both the target SSID and target subnet, then
finishes Cloud, NTP, password, and Home Assistant configuration.

### Firmware updates

Home Assistant communicates with Shellys locally and does not require Shelly
Cloud. Its update entity triggers the device's OTA process; Home Assistant does
not proxy the firmware image. A fully internet-blocked Shelly therefore cannot
download vendor firmware. Temporarily allow the device outbound internet access
for an update window, then remove that rule again. NTP-only access is not enough.

See the official [Home Assistant Shelly integration documentation](https://www.home-assistant.io/integrations/shelly/)
and [Shelly Gen2+ authentication documentation](https://shelly-api-docs.shelly.cloud/gen2/General/Authentication/).

### Credential cleanup

Rotate or delete any temporary UniFi administrator account created for this
migration. No UniFi credential is used or stored by the script.
