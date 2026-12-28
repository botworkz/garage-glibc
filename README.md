# garage-glibc

A docker image of [Garage](https://garagehq.deuxfleurs.fr/), the S3 store, built against glibc. Garage's own release is
built against musl, whose memory allocator costs it CPU time under load: with glibc's it needs less.

It is Garage's own source at the release's commit, with no line changed, built for size and speed. The image is
distroless and runs as `nonroot` (65532), who has to be able to write to Garage's directories. The program is `/garage`.
It is for x86-64, and the program by itself runs with glibc 2.35 or newer.

```console
docker build -t garage-glibc .
./test garage-glibc
```

Garage's web interface is in it, at `/ui/` on the admin port, whenever that port is on. It asks for an admin token. It
has the nodes, buckets, keys and tokens, but no list of a bucket's files.

Of the release's features these are left out: the K2V API, the `fjall` database, finding other nodes through Consul or
Kubernetes, traces over OTLP, and logs to syslog or journald.

## Updates

Everything is pinned. Dependabot updates the images that the build starts from, the actions, and the linters. It
can't update these, which are in the [Dockerfile](./Dockerfile):

- **Garage:** `GARAGE_VERSION`, `GARAGE_COMMIT`, `GARAGE_SHA256` and `RUST` move together, by hand. The build fails if
  they don't fit each other.
- **The web interface:** the three `WEBADMIN_…`, with Garage. The build fails if it isn't the version that Garage names.
- **Debian's packages for the build:** `DEBIAN_AT`, a time on [snapshot.debian.org](https://snapshot.debian.org/).

## Releases

[`VERSION`](./VERSION) is Garage's version and our count for it, such as `2.6.0.bw.001`; with `-dev` after it, it's no
release. Once a release lands on `main`, CI publishes it as `ghcr.io/botworkz/garage-glibc:2.6.0.bw.001`, and as
`latest`. The build fails if `VERSION` doesn't fit the Garage that the Dockerfile names.

## Licences

Garage and its web interface are under the
[AGPL, version 3](https://github.com/deuxfleurs-org/garage/blob/main-v2/LICENSE), and so is the program in the image.
This repository's own files are under the [GPL, version 3](./LICENSE).
