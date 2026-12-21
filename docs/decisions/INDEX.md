# Decisions

| Number | Title | Status | Decision |
| --- | --- | --- | --- |
| [0001](0001-seal-moves-to-the-host.md) | Every move over iCloud is sealed for the host's phone | accepted | Every move is sealed with HPKE for the host's key and signed by the sender, with no unsealed path, and players' phones only trust files the zone's owner wrote. |
