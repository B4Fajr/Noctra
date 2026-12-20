# Pair an iPhone

Noctra includes the Mac and iPhone clients. You supply a compatible relay. No hosted account or credentials are included.

1. Configure separate Mac and phone tokens on your relay. Use a different random value of at least 32 characters for each.
2. Save the Mac configuration at `~/Library/Application Support/Noctra/mac.json` and reopen Noctra.
3. Save the phone configuration as `Noctra-pair.json` beside [Noctra.js](../Noctra.js) in **iCloud Drive → Scriptable**. Run the script once to import the token into Keychain.

Both files use this format. Replace the placeholders and keep the files private.

```json
{"origin":"https://your-relay.example","token":"replace-with-this-device-token"}
```

## Relay protocol

Authenticate each device with its own bearer token. The Mac opens a secure WebSocket at `/mac`. Map phone requests to these actions.

| Request | Action |
| --- | --- |
| GET /timer | status |
| POST /add | add |
| POST /subtract | subtract |
| POST /power | power |
| POST /toggle-network | toggle-network |
| POST /focus | focus |

Send the Mac a JSON object with a fresh UUID in `id` and the mapped string in `action`. Return the [matching reply](n/Relay.swift) to the phone as JSON. Reject unknown routes and expired requests. Never queue commands for an offline Mac.

The relay sees timer, battery, power and connection status. Protect it like a remote control. The focus action asks apps to quit.
