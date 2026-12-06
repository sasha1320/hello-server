{{/* Chart name */}}
{{- define "hello-server.name" -}}
{{- .Chart.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Full name of all resources.
If the release name already contains the chart name, use the release name as is
(helm template hello-server ... -> "hello-server", not "hello-server-hello-server").
*/}}
{{- define "hello-server.fullname" -}}
{{- if contains .Chart.Name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name .Chart.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{/* Labels used by selectors: must never change after the first deploy */}}
{{- define "hello-server.selectorLabels" -}}
app.kubernetes.io/name: {{ include "hello-server.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{/* All labels: selector labels + extra info */}}
{{- define "hello-server.labels" -}}
{{ include "hello-server.selectorLabels" . }}
app.kubernetes.io/version: {{ .Values.image.tag | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
{{- end -}}
