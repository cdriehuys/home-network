# DNS: external lookups fail

**Symptom:** services that reach the internet fail, on Nomad, Kubernetes or
anywhere else. Lookups of outside names (`github.com`, image registries) fail
or work only sometimes, but `*.lan.qidux.com` names still resolve.
**Hosts:** the DNS Pis `ns1` (192.168.1.2) and `ns2` (192.168.1.3), running
unbound from [provisioning/dns.yml](../../provisioning/dns.yml).

## Impact

Clients use both Pis. Depending on the client, one bad Pi makes lookups fail
or slow down. Image pulls, certificate renewals and anything else that calls out start
failing. Fix it today.

## Triage

1. Ask each Pi for an outside name and for a local one:

   ```shell
   dig @192.168.1.2 cloudflare.com
   dig @192.168.1.3 cloudflare.com
   dig @192.168.1.3 pve.lan.qidux.com
   ```

   A healthy Pi answers `status: NOERROR` with the `ad` flag. A Pi that
   returns `SERVFAIL` for the outside name but answers the local one is the
   bad one. Local names go to the router, so they skip the failing check.
2. On the bad Pi, check the clock:

   ```shell
   ssh ansible@ns2 timedatectl
   ```

   A wrong `Local time` or `System clock synchronized: no` is the cause seen
   before.

**Why the clock matters:** unbound validates DNSSEC, and DNSSEC signatures are
valid only within a time window. With a wrong clock every outside answer looks
forged, so unbound returns `SERVFAIL`. The Pis have no hardware clock.
`fake-hwclock` restores the last saved time at boot, so after a long power-off
the clock is behind by however long the Pi was down. It can't fix itself:
`systemd-timesyncd` looks up its NTP servers by name through the Pi's own
unbound (`nameserver 127.0.0.1`), and that lookup fails for the same reason.

## Fix

1. Set the clock by hand to roughly the right time (UTC):

   ```shell
   sudo date -u -s "YYYY-MM-DD HH:MM:SS"
   ```

2. `sudo reboot`. This is what fixed it last time. With the clock close
   enough, DNSSEC works again, so `systemd-timesyncd` can resolve its servers
   and correct the rest.

## Verify

* `timedatectl` shows `System clock synchronized: yes`.
* `dig @<pi> cloudflare.com` returns `NOERROR` with the `ad` flag.
* The failing services retry and recover.

## Escalate

* **The clock is right but lookups still fail:** the cause is something else.
  Check unbound with `systemctl status unbound` and `journalctl -u unbound`.
  Check that the Pi can reach `1.1.1.1` on port 53, since unbound forwards
  everything outside the LAN there.
* **A Pi can't be fixed quickly:** stop it from answering
  (`sudo systemctl stop unbound`), so it stops giving bad answers and clients
  use the other Pi. Then rebuild it with
  [dns.yml](../../provisioning/dns.yml)
  ([provisioning README](../../provisioning/README.md)).
