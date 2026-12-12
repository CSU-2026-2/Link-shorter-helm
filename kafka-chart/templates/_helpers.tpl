{{- define "link-shorter-kafka.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "link-shorter-kafka.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name (include "link-shorter-kafka.name" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{- define "link-shorter-kafka.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
app.kubernetes.io/name: {{ include "link-shorter-kafka.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/part-of: link-shorter
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{- define "link-shorter-kafka.selectorLabels" -}}
app.kubernetes.io/name: {{ include "link-shorter-kafka.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}
