{{/* Component name. */}}
{{- define "link-shorter.name" -}}
{{- .Values.component.name | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/* Release-qualified component name. */}}
{{- define "link-shorter.fullname" -}}
{{- $name := include "link-shorter.name" . -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{/* Common labels. */}}
{{- define "link-shorter.labels" -}}
helm.sh/chart: {{ include "link-shorter.chart" . }}
{{ include "link-shorter.selectorLabels" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: link-shorter
{{- end -}}

{{/* API selector labels. */}}
{{- define "link-shorter.selectorLabels" -}}
app.kubernetes.io/name: {{ include "link-shorter.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: api
{{- end -}}

{{/* Migration selector labels. */}}
{{- define "link-shorter.migrationSelectorLabels" -}}
app.kubernetes.io/name: {{ include "link-shorter.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: migrations
{{- end -}}

{{/* Chart label. */}}
{{- define "link-shorter.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/* Service account name. */}}
{{- define "link-shorter.serviceAccountName" -}}
{{- if .Values.serviceAccount.create -}}
{{- default (include "link-shorter.fullname" .) .Values.serviceAccount.name -}}
{{- else -}}
{{- default "default" .Values.serviceAccount.name -}}
{{- end -}}
{{- end -}}
