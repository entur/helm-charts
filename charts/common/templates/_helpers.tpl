{{- define "name" -}}
{{ empty .Values.releaseName | ternary .Release.Name .Values.releaseName }}
{{- end -}}

{{- define "labels" }}
app: {{ empty .Values.releaseName | ternary .Release.Name .Values.releaseName }}
{{- if and (not .Values.appId) .Values.shortname }}
  {{- fail "shortname is deprecated. Use appId instead." }}
{{- end }}
appId: {{ .Values.appId }}
shortname: {{ .Values.appId }}
team: {{ .Values.team }}
common: {{ .Chart.Version }}
environment: {{ .Values.env }}
app.kubernetes.io/instance: {{ empty .Values.releaseName | ternary .Release.Name .Values.releaseName }}
app.kubernetes.io/managed-by: Helm
{{- if .Values.labels }}
{{ toYaml .Values.labels }}
{{- end }}
{{- end }}

{{- define "annotations" }}
meta.helm.sh/release-name: {{ empty .Values.releaseName | ternary .Release.Name .Values.releaseName }}
meta.helm.sh/release-namespace: {{ empty .Release.Namespace| ternary .Release.Name .Release.Namespace }}
{{- end }}



{{- define "securitycontext" }}
securityContext:
  allowPrivilegeEscalation: false
  runAsNonRoot: true
  capabilities:
    drop: ["ALL"]
  seccompProfile:
    type: RuntimeDefault
{{- end }}

{{- define "topologyspreadconstraints" }}
topologySpreadConstraints:
  - maxSkew: 3
    topologyKey: "kubernetes.io/hostname"
    whenUnsatisfiable: ScheduleAnyway
    labelSelector:
      matchLabels:
        app: {{ empty .Values.releaseName | ternary .Release.Name .Values.releaseName }}
  - maxSkew: 5
    topologyKey: "topology.kubernetes.io/zone"
    whenUnsatisfiable: ScheduleAnyway
    labelSelector:
      matchLabels:
        app: {{ empty .Values.releaseName | ternary .Release.Name .Values.releaseName }}
{{- end }}

{{- define "resources" }}
resources:
  limits:
    {{- if .cpuLimit }}
    cpu: "{{ .cpuLimit| float64 }}"
    {{- else if .startupCPUBoostEnabled }}
    {{- /* When CPU boost is enabled, set limit to 1.3x request so the boost operator has a ceiling to work within */}}
    cpu: "{{ printf "%.2f" (divf (mulf .cpu 13) 10) }}"
    {{- end }}
    memory: "{{ .memory }}Mi"
    {{- if .ephemeralStorageLimit }}
    ephemeral-storage: "{{ .ephemeralStorageLimit }}"
    {{- end }}
  requests:
    cpu: "{{ .cpu | float64 }}"
    memory: "{{ .memory }}Mi"
    {{- if .ephemeralStorage}}
    ephemeral-storage: "{{ .ephemeralStorage}}"
    {{- end }}
{{- end }}

{{- define "environment" }}
{{- $postgresInstances := list }}
{{- if .postgres.enabled }}
  {{- $postgresInstances = .postgres.instances | default list }}
  {{- if eq (len $postgresInstances) 0 }}
    {{- $postgresInstances = list (dict "secretKeyPrefix" "PG") }}
  {{- end }}
{{- end }}
env:
  - name: COMMON_ENV
    value: {{ .envLabel }}
  - name: OTEL_TRACES_EXPORTER
    value: "otlp"
  - name: OTEL_EXPORTER_OTLP_ENDPOINT
    value: "https://telemetry.googleapis.com"
  - name: OTEL_EXPORTER_OTLP_PROTOCOL
    value: "grpc"
  - name: OTEL_METRICS_EXPORTER
    value: "none"
  - name: OTEL_LOGS_EXPORTER
    value: "none"
  - name: OTEL_SERVICE_NAME
    value: "{{ .app }}"
  {{- range $i, $inst := $postgresInstances }}
  - name: {{ $inst.secretKeyPrefix }}HOST
    value: "localhost"
  - name: {{ $inst.secretKeyPrefix }}PORT
    value: "{{ $inst.port | default (add 5432 $i) }}"
  {{- end }}
  {{- if .env }}
  {{- toYaml .env | nindent 2 }}
  {{ end }}
{{- if or .envFrom .configmap.enabled (gt (len $postgresInstances) 0) .secrets}}
envFrom:
  {{- if .envFrom }}
  {{- toYaml .envFrom | nindent 2 }}
  {{- end }}
  {{- if .configmap.enabled }}
  - configMapRef:
      name: {{ .releaseName }}
  {{- end }}
  {{- if gt (len $postgresInstances) 0 }}
  - secretRef:
  {{- if .postgres.credentialsSecret }}
      name: {{ .postgres.credentialsSecret }}
  {{- else }}
      name: {{ .releaseName }}-sql-credentials
  {{- end }}
  {{- end }}
  {{- if .secrets }}
  {{- range $secret, $secretValue := .secrets }}
  - secretRef:
      name: {{ $.releaseName }}-{{ $secret }}
  {{- end }}
  {{- end }}
{{- end }}
{{ end }}

{{- define "probes" }}
livenessProbe:
  httpGet:
    path: {{ .probes.liveness.path }}
    port: {{ .probes.liveness.port | default .internalPort }}
  initialDelaySeconds: {{ .probes.liveness.initialDelaySeconds | default 0 }}
  successThreshold: {{ .probes.liveness.successThreshold | default 1 }}
  failureThreshold: {{ .probes.liveness.failureThreshold | default 6 }}
  periodSeconds: {{ .probes.liveness.periodSeconds | default 5 }}
readinessProbe:
  httpGet:
    path: {{ .probes.readiness.path }}
    port: {{ .probes.readiness.port | default .internalPort }}
  initialDelaySeconds: {{ .probes.readiness.initialDelaySeconds | default 0 }}
  successThreshold: {{ .probes.readiness.successThreshold | default 1 }}
  failureThreshold: {{ .probes.readiness.failureThreshold | default 6 }}
  periodSeconds: {{ .probes.readiness.periodSeconds | default 5 }}
startupProbe:
  {{- if .probes.startup.path }}
  httpGet:
    path: {{ .probes.startup.path }}
    port: {{ .probes.startup.port | default .internalPort }}
  {{- else }}
  tcpSocket:
    port: {{ .probes.startup.port | default .internalPort }}
  {{- end }}
  failureThreshold: {{ .probes.startup.failureThreshold | default 300  }}
  periodSeconds: {{ .probes.startup.periodSeconds | default 1 }}
{{- end }}

{{- define "grpcprobes" }}
startupProbe:
  grpc:
    port: {{ ((.probes.startup).grpc).port | default .internalPort }}
  initialDelaySeconds: 10
  failureThreshold: 30
  periodSeconds: 10
readinessProbe:
  grpc:
    port: {{ ((.probes.readiness).grpc).port | default .internalPort }}
  initialDelaySeconds: 10
  periodSeconds: 10
  timeoutSeconds: 5
livenessProbe:
  grpc:
    port: {{ ((.probes.liveness).grpc).port | default .internalPort }}
  initialDelaySeconds: 10
  periodSeconds: 10
  timeoutSeconds: 5
{{- end }}
{{- define "gcloud_sql_proxy" }}
- name: "{{ .app }}-sql-proxy"
  image: gcr.io/cloud-sql-connectors/cloud-sql-proxy:2.21.2
  command:
    - "/cloud-sql-proxy"
    - "--structured-logs"
    - "--quiet"
    - "--max-sigterm-delay={{ .postgres.maxSigtermDelay | default "30s" }}"
    - "--http-port=9801"
    - "--http-address=0.0.0.0"
    - "--prometheus"
    - "--port=5432"
  ports:
    - name: metrics
      containerPort: 9801
      protocol: TCP
  envFrom:
  - secretRef:
      name: {{ .releaseName }}-sql-proxy
  securityContext:
    runAsNonRoot: true
    allowPrivilegeEscalation: false
    capabilities:
      drop: ["ALL"]
    seccompProfile:
      type: RuntimeDefault
  resources:
    limits:
      {{- if .postgres.cpuLimit }}
      cpu: "{{ .postgres.cpuLimit }}"
      {{- end }}
      memory: "{{ .postgres.memory }}Mi"
    requests:
      cpu: "{{ .postgres.cpu }}"
      memory: "{{ .postgres.memory }}Mi"
{{- end }}

{{- define "hpa.enabled" -}}
  {{- if .forceReplicas -}}
    {{- printf "false" -}}
  {{- else -}}
    {{- printf "true" -}}
  {{- end -}}
{{- end -}}

{{- define "hpa.minReplicas" -}}
  {{- .replicas | default 2 -}}
{{- end -}}

{{- /*
Resolves the containers to render and applies .Values.containerOverrides on top of them.
Helm templates can only return strings, so the results are stored in the passed context:
  {{- $ctx := dict "Values" .Values -}}
  {{- include "containers" $ctx -}}
  {{- $containers := $ctx.containers -}}
  {{- $container := $ctx.container -}}
$ctx.container replaces .Values.container for pod-level fields (uid, prometheus): it is the overridden
container when using the single `container`, and .Values.container as before when using `containers`.
*/}}
{{- define "containers" -}}
  {{- $app := .Values.app -}}
  {{- $overrides := .Values.containerOverrides | default dict -}}
  {{- $containers := list -}}
  {{- $names := list -}}
  {{- range (.Values.containers | default (list .Values.container)) -}}
    {{- $name := .name | default $app -}}
    {{- $names = append $names $name -}}
    {{- $container := deepCopy . -}}
    {{- $override := get $overrides $name -}}
    {{- if $override -}}
      {{- include "deepMerge" (dict "dst" $container "src" $override) -}}
    {{- end -}}
    {{- $containers = append $containers $container -}}
  {{- end -}}
  {{- range $name, $_ := $overrides -}}
    {{- if not (has $name $names) -}}
      {{- fail (printf "containerOverrides.%s does not match any container. Valid container names: %s" $name (join ", " $names)) -}}
    {{- end -}}
  {{- end -}}
  {{- $_ := set . "containers" $containers -}}
  {{- $_ := set . "container" (ternary (first $containers) .Values.container (empty .Values.containers)) -}}
{{- end -}}

{{- /*
Recursively merges .src into .dst (mutating .dst). Unlike sprig's mergeOverwrite, values such as
false, 0 and null in .src also override .dst. Lists are replaced, not merged.
*/}}
{{- define "deepMerge" -}}
  {{- $dst := .dst -}}
  {{- range $key, $value := .src -}}
    {{- $current := get $dst $key -}}
    {{- if and (kindIs "map" $value) (kindIs "map" $current) -}}
      {{- include "deepMerge" (dict "dst" $current "src" $value) -}}
    {{- else -}}
      {{- $_ := set $dst $key $value -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
