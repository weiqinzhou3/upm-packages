{{- $cluster := .Values.cluster | default dict -}}
{{- $topology := .Values.topology | default dict -}}
{{- $keeper := .Values.keeper | default dict -}}
{{- $clusterName := default "upm_cluster" (get $cluster "name") -}}
{{- $shards := int (default 1 (get $topology "shards")) -}}
{{- $replicasPerShard := int (default 2 (get $topology "replicasPerShard")) -}}
{{- $keeperReplicas := int (default 3 (get $keeper "replicas")) -}}
<clickhouse>
  <logger>
    <level>information</level>
    <log>{{ "{{" }} getenv "LOG_MOUNT" {{ "}}" }}/clickhouse-server.log</log>
    <errorlog>{{ "{{" }} getenv "LOG_MOUNT" {{ "}}" }}/clickhouse-server.err.log</errorlog>
    <size>1000M</size>
    <count>10</count>
  </logger>
  <listen_host>0.0.0.0</listen_host>
  <tcp_port>{{ "{{" }} getenv "CLICKHOUSE_TCP_PORT" "9000" {{ "}}" }}</tcp_port>
  <http_port>{{ "{{" }} getenv "CLICKHOUSE_HTTP_PORT" "8123" {{ "}}" }}</http_port>
  <interserver_http_port>{{ "{{" }} getenv "CLICKHOUSE_INTERSERVER_PORT" "9009" {{ "}}" }}</interserver_http_port>
  <prometheus>
    <endpoint>{{ "{{" }} getenv "CLICKHOUSE_METRICS_PATH" "/metrics" {{ "}}" }}</endpoint>
    <port>{{ "{{" }} getenv "CLICKHOUSE_METRICS_PORT" "9363" {{ "}}" }}</port>
    <metrics>true</metrics>
    <events>true</events>
    <asynchronous_metrics>true</asynchronous_metrics>
  </prometheus>
  <path>{{ "{{" }} getenv "CLICKHOUSE_DATA_DIR" {{ "}}" }}/</path>
  <tmp_path>{{ "{{" }} getenv "CLICKHOUSE_DATA_DIR" {{ "}}" }}/tmp/</tmp_path>
  <user_files_path>{{ "{{" }} getenv "CLICKHOUSE_DATA_DIR" {{ "}}" }}/user_files/</user_files_path>
  <format_schema_path>{{ "{{" }} getenv "CLICKHOUSE_DATA_DIR" {{ "}}" }}/format_schemas/</format_schema_path>

{{ "{{- $serviceName := getenv \"SERVICE_NAME\" }}" }}
{{ "{{- $namespace := getenv \"NAMESPACE\" }}" }}
{{ "{{- $tcpPort := getenv \"CLICKHOUSE_TCP_PORT\" \"9000\" }}" }}
{{ "{{- $clusterSecret := sha256sum (printf \"%s:%s\" $serviceName (getenv \"AES_SECRET_KEY\")) }}" }}
  <remote_servers>
    <{{ $clusterName }}>
      <secret>{{ "{{" }} $clusterSecret {{ "}}" }}</secret>
      <allow_distributed_ddl_queries>true</allow_distributed_ddl_queries>
{{- range $shardIndex := until $shards }}
      <shard>
        <internal_replication>true</internal_replication>
{{- range $replicaIndex := until $replicasPerShard }}
{{- $unitIndex := add (mul $shardIndex $replicasPerShard) $replicaIndex }}
        <replica>
          <host>{{ "{{" }} $serviceName {{ "}}" }}-{{ $unitIndex }}.{{ "{{" }} $serviceName {{ "}}" }}-headless-svc.{{ "{{" }} $namespace {{ "}}" }}.svc.cluster.local</host>
          <port>{{ "{{" }} $tcpPort {{ "}}" }}</port>
        </replica>
{{- end }}
      </shard>
{{- end }}
    </{{ $clusterName }}>
  </remote_servers>

  <zookeeper>
{{ "{{- $keeperServiceName := getenv \"CLICKHOUSE_KEEPER_SERVICE_NAME\" (printf \"%s-keeper\" (getenv \"SERVICE_GROUP_NAME\" $serviceName)) }}" }}
{{ "{{- $keeperPort := getenv \"CLICKHOUSE_KEEPER_PORT\" \"9181\" }}" }}
{{- range $i := until $keeperReplicas }}
    <node>
      <host>{{ "{{" }} $keeperServiceName {{ "}}" }}-{{ $i }}.{{ "{{" }} $keeperServiceName {{ "}}" }}-headless-svc.{{ "{{" }} $namespace {{ "}}" }}.svc.cluster.local</host>
      <port>{{ "{{" }} $keeperPort {{ "}}" }}</port>
    </node>
{{- end }}
  </zookeeper>

  <distributed_ddl>
    <path>/clickhouse/task_queue/ddl/{{ "{{" }} $serviceName {{ "}}" }}</path>
  </distributed_ddl>

{{ "{{- $unitSN := atoi (getenv \"UNIT_SN\" \"0\") }}" }}
{{ printf "{{- $runtimeReplicasPerShard := atoi (getenv \"CLICKHOUSE_REPLICAS_PER_SHARD\" \"%d\") }}" $replicasPerShard }}
{{ "{{- $runtimeShardIndex := div $unitSN $runtimeReplicasPerShard }}" }}
{{ "{{- $runtimeReplicaIndex := sub $unitSN (mul $runtimeShardIndex $runtimeReplicasPerShard) }}" }}
  <macros>
    <cluster>{{ $clusterName }}</cluster>
    <shard>{{ "{{" }} printf "shard%02d" (add $runtimeShardIndex 1) {{ "}}" }}</shard>
    <replica>{{ "{{" }} printf "replica%02d" (add $runtimeReplicaIndex 1) {{ "}}" }}</replica>
  </macros>

  <profiles>
    <default>
      <max_threads>{{ "{{" }} getv "/settings/max_threads" {{ "}}" }}</max_threads>
      <max_memory_usage>{{ "{{" }} getv "/settings/max_memory_usage" {{ "}}" }}</max_memory_usage>
      <max_execution_time>{{ "{{" }} getv "/settings/max_execution_time" {{ "}}" }}</max_execution_time>
      <log_queries>{{ "{{" }} getv "/settings/log_queries" {{ "}}" }}</log_queries>
    </default>
  </profiles>

{{ "{{- $adminSecretName := getenv \"CLICKHOUSE_ADMIN_SECRET_NAME\" (getenv \"SECRET_NAME\") }}" }}
{{ "{{- $adminPasswordKey := getenv \"CLICKHOUSE_ADMIN_PASSWORD_KEY\" \"CLICKHOUSE_ADMIN_PASSWORD\" }}" }}
{{ "{{- $adminPasswordSha256 := sha256sum (AESCTRDecrypt (secretRead $adminSecretName (getenv \"NAMESPACE\") $adminPasswordKey)) }}" }}
  <users>
    <default>
      <password_sha256_hex>{{ "{{" }} $adminPasswordSha256 {{ "}}" }}</password_sha256_hex>
      <profile>default</profile>
      <networks>
        <ip>127.0.0.1</ip>
        <ip>::1</ip>
      </networks>
      <access_management>0</access_management>
    </default>
    <admin>
      <password_sha256_hex>{{ "{{" }} $adminPasswordSha256 {{ "}}" }}</password_sha256_hex>
      <profile>default</profile>
      <networks>
        <ip>::/0</ip>
      </networks>
      <access_management>1</access_management>
    </admin>
  </users>

  <backups>
    <allowed_disk>backups</allowed_disk>
    <allowed_path>{{ "{{" }} getenv "CLICKHOUSE_DATA_DIR" {{ "}}" }}/backups/</allowed_path>
  </backups>
</clickhouse>
