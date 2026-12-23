{{/* 이미지 주소. 태그가 비었거나 latest면 렌더링을 멈춘다. */}}
{{- define "lms.image" -}}
{{- if not .image.repository }}{{ fail (printf "%s.image.repository가 비어 있다" .name) }}{{ end -}}
{{- $tag := toString .image.tag -}}
{{- if not $tag }}{{ fail (printf "%s.image.tag가 비어 있다. 커밋 해시를 넣는다" .name) }}{{ end -}}
{{- if eq $tag "latest" }}{{ fail (printf "%s.image.tag에 latest는 쓸 수 없다" .name) }}{{ end -}}
{{- printf "%s:%s" .image.repository $tag -}}
{{- end -}}

{{- define "lms.selector" -}}
app.kubernetes.io/name: {{ .name }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
{{- end -}}

{{- define "lms.labels" -}}
{{ include "lms.selector" . }}
app.kubernetes.io/part-of: lms
app.kubernetes.io/managed-by: {{ .root.Release.Service }}
helm.sh/chart: {{ .root.Chart.Name }}-{{ .root.Chart.Version }}
{{- end -}}

{{/*
켜진 워크로드 전체(이름 → 설정). 모든 템플릿이 이 목록 하나를 쓴다.
워커는 api 이미지와 api 서비스 계정을 쓰므로 api가 꺼져 있으면 함께 꺼진다.
*/}}
{{- define "lms.workloads" -}}
{{- $out := dict -}}
{{- range $name := list "web" "api" "mcp" "litellm" "smoke" -}}
{{- $w := index $.Values $name -}}
{{- if $w.enabled -}}
{{- $img := include "lms.image" (dict "name" $name "image" $w.image) -}}
{{- $_ := set $out $name (merge (dict "image" $img) (deepCopy $w) (dict "serviceAccountName" $name "ownServiceAccount" true)) -}}
{{- end -}}
{{- end -}}
{{- if $.Values.api.enabled -}}
{{- $img := include "lms.image" (dict "name" "api" "image" $.Values.api.image) -}}
{{- range $name, $w := $.Values.workers -}}
{{- if $w.enabled -}}
{{- $_ := set $out $name (merge (dict "image" $img) (deepCopy $w) (dict "serviceAccountName" "api" "backend" true)) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- toYaml $out -}}
{{- end -}}

{{/* 컨테이너 env. OTel → (백엔드 공통) → 워크로드 env 순서로 덮어쓴다. */}}
{{- define "lms.env" -}}
{{- $env := dict -}}
{{- if .root.Values.global.otelEndpoint -}}
{{- $_ := set $env "OTEL_EXPORTER_OTLP_ENDPOINT" .root.Values.global.otelEndpoint -}}
{{- $_ := set $env "OTEL_SERVICE_NAME" .name -}}
{{- end -}}
{{- if eq .name "api" }}{{ $env = merge (include "lms.systemStatusEnv" .root | fromYaml) $env }}{{ end -}}
{{- if .w.backend }}{{ $env = merge (deepCopy (.w.env | default dict)) .root.Values.backendEnv $env }}{{ else }}{{ $env = merge (deepCopy (.w.env | default dict)) $env }}{{ end -}}
{{- range $k, $v := $env }}
- name: {{ $k }}
  value: {{ $v | toString | quote }}
{{- end }}
{{- end -}}

{{/*
관리자 "시스템 상태" 화면용 api 환경 변수(app/backend/admin/system_status.py).
파드 선택자는 차트가 모든 파드에 붙이는 instance 라벨로 고르고, 훅 Job(migrate·seed) 파드는 뺀다.
서비스 이름은 app.kubernetes.io/name 라벨(web·api·review-worker…)로 나뉜다.
*/}}
{{- define "lms.systemStatusEnv" -}}
{{- if .Values.api.rbac.enabled }}
LMS_KUBERNETES_POD_SELECTOR: {{ printf "app.kubernetes.io/instance=%s,app.kubernetes.io/name notin (migrate,seed)" .Release.Name | quote }}
{{- end }}
LMS_IMAGE_TAG: {{ .Values.api.image.tag | toString | quote }}
LMS_GIT_COMMIT: {{ .Values.api.image.tag | toString | quote }}
LMS_DEPLOYMENT_VERSION: {{ .Values.deploymentVersion | default .Chart.AppVersion | quote }}
{{- with .Values.api.deployedAt }}
LMS_DEPLOYED_AT: {{ . | toString | quote }}
{{- end }}
{{- end -}}

{{/* probe: exec 명령이 있으면 exec, 아니면 포트와 경로가 있을 때 httpGet. */}}
{{- define "lms.probes" -}}
{{- $p := .probes | default dict -}}
{{- if $p.exec }}
readinessProbe:
  exec:
    command: {{- toYaml $p.exec | nindent 6 }}
  periodSeconds: 10
  timeoutSeconds: 5
livenessProbe:
  exec:
    command: {{- toYaml $p.exec | nindent 6 }}
  initialDelaySeconds: 30
  periodSeconds: 30
  timeoutSeconds: 5
{{- else if and .port $p.readinessPath }}
{{- with $p.startupSeconds }}
startupProbe:
  httpGet:
    path: {{ $p.livenessPath | default $p.readinessPath }}
    port: http
  periodSeconds: 10
  timeoutSeconds: 3
  failureThreshold: {{ div . 10 }}
{{- end }}
readinessProbe:
  httpGet:
    path: {{ $p.readinessPath }}
    port: http
  initialDelaySeconds: 5
  periodSeconds: 10
  timeoutSeconds: 3
  failureThreshold: 3
livenessProbe:
  httpGet:
    path: {{ $p.livenessPath | default $p.readinessPath }}
    port: http
  initialDelaySeconds: 20
  periodSeconds: 20
  timeoutSeconds: 3
  failureThreshold: 3
{{- end }}
{{- end -}}

{{/* ExternalSecret 하나. data: 환경 변수 이름 → JSON 키(비우면 비밀값 문자열 전체). */}}
{{- define "lms.externalSecret" -}}
{{- $es := index .root.Values.externalSecrets .name | required (printf "externalSecrets.%s가 values에 없다" .name) -}}
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: lms-{{ .name }}
  labels: {{- include "lms.labels" (dict "name" .name "root" .root) | nindent 4 }}
  annotations:
    {{- if .hook }}
    argocd.argoproj.io/hook: PreSync
    argocd.argoproj.io/hook-weight: "-1"
    argocd.argoproj.io/hook-delete-policy: BeforeHookCreation
    {{- else }}
    argocd.argoproj.io/sync-wave: "-1"
    {{- end }}
spec:
  refreshInterval: {{ .root.Values.global.secretRefreshInterval }}
  secretStoreRef:
    kind: ClusterSecretStore
    name: {{ .root.Values.global.secretStore }}
  target:
    name: lms-{{ .name }}
    creationPolicy: Owner
  data:
    {{- range $envName, $prop := $es.data }}
    - secretKey: {{ $envName }}
      remoteRef:
        key: {{ $es.remoteKey }}
        {{- if $prop }}
        property: {{ $prop }}
        {{- end }}
    {{- end }}
{{- end -}}
