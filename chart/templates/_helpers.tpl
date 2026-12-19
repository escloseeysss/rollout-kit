{{- define "rollout-kit.name" -}}
http-{{ .Release.Name }}
{{- end -}}

{{- define "rollout-kit.selector" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name | quote }}
{{- end -}}

{{- define "rollout-kit.labels" -}}
{{ include "rollout-kit.selector" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version | replace "+" "_" }}
{{- end -}}

{{- define "rollout-kit.image" -}}
{{- with .Values.image -}}
{{- if .digest -}}
{{ printf "%s@%s" .repository .digest }}
{{- else -}}
{{ printf "%s:%s" .repository .tag }}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "rollout-kit.validate" -}}
{{- if contains "." .Release.Name -}}
{{- fail "use a release name without dots for the Service DNS label" -}}
{{- end -}}
{{- $hpa := .Values.autoscaling -}}
{{- $floor := ternary $hpa.minReplicas .Values.replicas $hpa.enabled -}}
{{- if and $hpa.enabled (gt (int $hpa.minReplicas) (int $hpa.maxReplicas)) -}}
{{- fail "autoscaling.minReplicas cannot exceed autoscaling.maxReplicas" -}}
{{- end -}}
{{- if and .Values.pdb.enabled (ge (int .Values.pdb.minAvailable) (int $floor)) -}}
{{- fail (printf "pdb.minAvailable must be below the replica floor (%d) to allow an eviction" (int $floor)) -}}
{{- end -}}
{{- if gt (int .Values.resources.memoryRequestMi) (int .Values.resources.memoryLimitMi) -}}
{{- fail "resources.memoryRequestMi cannot exceed resources.memoryLimitMi" -}}
{{- end -}}
{{- if and (not .Values.image.digest) (eq .Values.image.tag "latest") -}}
{{- fail "replace image.tag=latest with a version or set image.digest" -}}
{{- end -}}
{{- end -}}
