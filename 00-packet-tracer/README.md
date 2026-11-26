# Stage 0: Network segmentation in Packet Tracer

Before touching Azure I wanted to understand the basics properly: subnets, a router between them, a rule that filters traffic, and what each kind of mistake looks like from the outside. Azure network security groups do a similar job to the ACL here, with some important differences that I ran into.

## Design

Three zones joined by one router, R1 (a Cisco 2911). Each zone has a switch and a PC.

| Zone | Network | R1 interface | PC | PC address |
|---|---|---|---|---|
| Internet | 203.0.113.0/24 | Gig0/0, 203.0.113.1 | Internet-PC | 203.0.113.10 |
| Web | 10.0.1.0/24 | Gig0/1, 10.0.1.1 | Web-PC | 10.0.1.10 |
| Backend | 10.0.2.0/24 | Gig0/2, 10.0.2.1 | Backend-PC | 10.0.2.10 |

Each PC uses R1's address on its own subnet as its default gateway. I used 203.0.113.0/24 for the internet side because it is a range reserved for documentation.

![the finished topology with all links up](screenshots/baseline-topology.png)

*The finished topology with all links up.*

## The rule

The goal was that the internet side can reach the web zone but not the backend. I applied one extended ACL inbound on Gig0/0, the internet-facing port:

```
ip access-list extended INTERNET-IN
 deny ip 203.0.113.0 0.0.0.255 10.0.2.0 0.0.0.255
 permit ip any any

interface GigabitEthernet0/0
 ip access-group INTERNET-IN in
```

The router checks the rules from the top and stops at the first match. The `permit ip any any` is there because every ACL ends with an invisible deny, so without it all other traffic would be dropped as well. The `0.0.0.255` is a wildcard mask, which is the subnet mask turned around: the first three numbers must match and the last can be anything.

The full running config is in [`r1-config.txt`](r1-config.txt). I removed the line with the simulated device serial number before saving it, which is a habit I would keep for real devices. The hostname in the file is still `Router`, but it is R1 in the diagram.

## Tests

| From | To | Result |
|---|---|---|
| Internet-PC | Web-PC, 10.0.1.10 | Works |
| Internet-PC | Backend-PC, 10.0.2.10 | Blocked. R1 answers "destination host unreachable" |
| Web-PC | Backend-PC, 10.0.2.10 | Works |
| Web-PC | Internet-PC, 203.0.113.10 | Works |
| Backend-PC | Internet-PC, 203.0.113.10 | Fails with a timeout |

The first ping in each batch sometimes times out once. That is the PC doing ARP to find the next device, and the later packets get through. The replies from across the router show `TTL=127`, because the PCs start at 128 and the router takes one off.

### The last test: the ACL is stateless

I expected Backend-PC to be able to reach the internet, since the rule is about traffic from the internet to the backend. It did not. A ping is two packets. The request leaves through Gig0/0, which the ACL does not check because it only looks at packets coming in. The reply comes back in through Gig0/0 with source 203.0.113.10 and destination 10.0.2.10, which matches the deny rule exactly, so R1 drops it. The ACL has no memory that Backend-PC started the conversation.

It also explains the two different messages. When the blocked packet is the request, R1 tells the sender, so the pinging PC sees "unreachable". When the blocked packet is the reply, the notice goes to Internet-PC, and Backend-PC just times out.

This matters for Azure. NSGs are stateful, so if a connection is allowed in one direction the return traffic is allowed automatically. I only have to think about who is allowed to start a conversation. Stage 1 tests this.

## Faults I introduced

For each fault I wrote down the symptom, how I found it, and the fix, and put the network back to working order before the next one.

### Fault A: wrong default gateway

I set Web-PC's gateway to 10.0.1.2, an address nothing uses. Pinging the router at 10.0.1.1 still worked, because it is on the same subnet and needs no gateway. Pinging anything on another subnet timed out. `ipconfig` showed the wrong gateway, and a ping to 10.0.1.2 got no reply, so nothing owned that address. I set it back to 10.0.1.1 and the pings worked.

![ping to 10.0.1.1 works, pings to 10.0.2.10 and 203.0.113.10 time out](screenshots/A1-Symptom.png)

*Ping to 10.0.1.1 works, pings to 10.0.2.10 and 203.0.113.10 time out.*

![ipconfig showing gateway 10.0.1.2, and the failed ping to it](screenshots/A2-diagnosis.png)

*`ipconfig` showing gateway 10.0.1.2, and the failed ping to it.*

![successful pings after the fix](screenshots/A3-fixed.png)

*Successful pings after the fix.*

### Fault B: wrong IP address

I changed Backend-PC's address to 10.0.3.10 and left the mask and gateway alone. Pings to its own gateway and to Web-PC failed. The link lights were green, so the cabling was fine. `ipconfig` showed the problem: the PC was in 10.0.3.0/24 and its gateway, 10.0.2.1, was in 10.0.2.0/24. A PC can only reach its gateway if they share a subnet. I set the address back to 10.0.2.10.

![failed pings from Backend-PC](screenshots/B1-symptom.png)

*Failed pings from Backend-PC.*

![ipconfig showing 10.0.3.10 with gateway 10.0.2.1](screenshots/B2-diagnosis.png)

*`ipconfig` showing 10.0.3.10 with gateway 10.0.2.1.*

![ping to 10.0.2.10 succeeding after the fix](screenshots/B3-fixed.png)

*Ping to 10.0.2.10 succeeding after the fix.*

### Fault C: ACL rules in the wrong order

This one does not cause an outage. It opens a hole. I added a permit rule numbered 5, above the deny at 10:

```
ip access-list extended INTERNET-IN
 5 permit ip 203.0.113.0 0.0.0.255 10.0.2.0 0.0.0.255
```

Internet-PC could now ping the backend, even though the deny rule was still in the list. `show access-lists` explained it. The new rule 5 had counted the pings, and the deny's counter had not moved from its earlier value of 4, because the router never got that far. I removed it with `no 5`, and the ping failed again.

The match counters are the evidence I would reach for first on a real router. The same mistake is possible in Azure, since NSG rules also run in priority order and the first match wins. I made it on purpose in Stage 3.

![Internet-PC pinging 10.0.2.10 successfully](screenshots/C1-symptom.png)

*Internet-PC pinging 10.0.2.10 successfully.*

![show access-lists with rule 5 matching and rule 10's count unchanged](screenshots/C2-diagnosis.png)

*`show access-lists` with rule 5 matching and rule 10's count unchanged.*

![no 5 and show access-lists with only rules 10 and 20](screenshots/C3-fixed1.png)

*`no 5` and `show access-lists` with only rules 10 and 20.*

![the ping failing again with "destination host unreachable"](screenshots/C3-fixed2.png)

*The ping failing again with "destination host unreachable".*

## What went wrong along the way

When I configured Gig0/0 I typed the mask as `225.225.225.0` instead of `255.255.255.0`. The router refused it, so the interface had no address and `show ip interface brief` showed `unassigned`. A mask has to be a solid run of 1s followed by 0s. 255 is `11111111`, and 225 is `11100001`, so it cannot be a mask.

## What I took from it

- The same ping can fail for several different reasons, and the checks are always the same: link, address, gateway, route, then rules.
- Counters tell you which rule matched, and rule order matters as much as the rules themselves.
- A stateless filter has to be thought about in both directions, and a stateful one does not.

## Files

- `stage0-network.pkt`: the Packet Tracer file
- `r1-config.txt`: R1 running config in its final working state
- `screenshots/`: the images above
