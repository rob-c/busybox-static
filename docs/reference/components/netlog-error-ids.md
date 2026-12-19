# netlog and error ids

## What it does

`src/include/netlog.h` is the networking debug channel (`struct nlog`): applets
log a line per request, connection or frame when asked, to stderr or a file,
without changing their normal output. `src/include/error_ids.h` is the catalogue
behind `why` and `run -I`: stable error ids, their meanings, and where each is
raised.

## How it does it

`nlog` is a small struct with a level, a destination and a timestamp prefix;
applets call it at the points where a protocol decision is made, so a failing
session can be replayed from the log. Error ids are registered by the code that
raises them and looked up by `why`, which prints the id with its explanation
rather than making a reader search the source.

## Why that's useful

Network bugs are timing bugs: the request that was never sent, the header that
arrived in two reads. A protocol-level log at the decision points is the only
way to see that after the fact. Error ids exist because an id in a log that
nobody can look up is a dead end — the answer should be one command away.
