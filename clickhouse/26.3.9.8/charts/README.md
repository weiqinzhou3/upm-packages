# clickhouse-26.3.9.8

This chart packages ClickHouse `26.3.9.8` for UPM.

It provides:

- a ClickHouse `PodTemplate`
- ClickHouse configuration templates
- default ClickHouse parameter values
- ClickHouse parameter metadata
- a `unit-agent` sidecar using `quay.io/upmio/clickhouse-agent:26.3`

## Topology values

The chart renders ClickHouse topology through a single UPMIO `UnitSet`.

Default topology:

```yaml
cluster:
  name: upm_cluster
topology:
  shards: 1
  replicasPerShard: 2
keeper:
  replicas: 3
```

`topology.shards` and `topology.replicasPerShard` must be positive integers.
The ClickHouse Server `UnitSet.spec.units` must equal:

```text
topology.shards * topology.replicasPerShard
```

Unit index mapping:

```text
unit 0 -> shard01 replica01
unit 1 -> shard01 replica02
unit 2 -> shard02 replica01
unit 3 -> shard02 replica02
```

Rendered `remote_servers` hostnames follow the stable headless service pattern:

```text
<unitset-name>-<unit-index>.<unitset-name>-headless-svc.<namespace>.svc.cluster.local
```

The `remote_servers` cluster renders a shared secret derived from runtime Secret
material. This lets Distributed table queries authenticate between replicas
without storing a plaintext remote password in the cluster definition.

Per-instance macros are derived from `unit-operator/unit.sn`:

```xml
<macros>
  <cluster>upm_cluster</cluster>
  <shard>shardXX</shard>
  <replica>replicaYY</replica>
</macros>
```

Recommended `ReplicatedMergeTree` Keeper path strategy:

```sql
ReplicatedMergeTree(
  '/clickhouse/tables/{cluster}/{shard}/{database}/{table}',
  '{replica}'
)
```

The package renders a service-scoped distributed DDL queue:

```xml
<distributed_ddl>
  <path>/clickhouse/task_queue/ddl/<unitset-name></path>
</distributed_ddl>
```

This enables validation and DBA-managed `ON CLUSTER` DDL without taking
ownership of user business schemas.

This package only renders topology and validation primitives. It does not
create, alter, or drop user business local tables or Distributed tables.
Business table lifecycle remains DBA/application-owned.
