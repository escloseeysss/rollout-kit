require "minitest/autorun"
require "open3"
require "yaml"

class RenderTest < Minitest::Test
  def template(*args, release: "orders")
    Open3.capture3({"KUBECONFIG" => "/dev/null"}, ENV.fetch("HELM", "helm"),
                   "template", release, "chart", *args)
  end

  def render(*args, **options)
    output, error, status = template(*args, **options)
    assert status.success?, error
    manifests = YAML.load_stream(output)
    objects = manifests.to_h { |doc| [doc.fetch("kind"), doc] }
    assert_equal manifests.size, objects.size, "duplicate resource kind"
    objects
  end

  def test_default_rollout
    objects = render
    deployment = objects.fetch("Deployment").fetch("spec")
    assert_equal 2, deployment.fetch("replicas")
    assert_equal({"maxUnavailable" => 0, "maxSurge" => 1}, deployment.dig("strategy", "rollingUpdate"))
    assert_equal 1, objects.dig("PodDisruptionBudget", "spec", "minAvailable")
    refute objects.key?("HorizontalPodAutoscaler")
  end

  def test_dev_allows_single_node_drain
    objects = render("-f", "examples/dev.yaml")
    assert_equal %w[Deployment Service], objects.keys.sort
    assert_equal 1, objects.dig("Deployment", "spec", "replicas")
  end

  def test_hpa_owns_replicas
    objects = render("-f", "examples/production.yaml", "--set", "replicas=1")
    hpa = objects.fetch("HorizontalPodAutoscaler").fetch("spec")
    refute objects.dig("Deployment", "spec").key?("replicas")
    assert_equal objects.dig("Deployment", "metadata", "name"), hpa.dig("scaleTargetRef", "name")
    assert_equal [3, 12], hpa.values_at("minReplicas", "maxReplicas")
    assert_equal 65, hpa.dig("metrics", 0, "resource", "target", "averageUtilization")
    assert_equal "250m", objects.dig("Deployment", "spec", "template", "spec",
                                     "containers", 0, "resources", "requests", "cpu")
  end

  def test_selectors_are_release_specific
    objects = render
    deployment = objects.fetch("Deployment").fetch("spec")
    labels = deployment.dig("template", "metadata", "labels")
    assert_equal labels, deployment.dig("selector", "matchLabels")
    assert_equal labels, objects.dig("Service", "spec", "selector")
    assert_equal labels, objects.dig("PodDisruptionBudget", "spec", "selector", "matchLabels")
    assert_equal labels, deployment.dig("template", "spec", "topologySpreadConstraints",
                                        0, "labelSelector", "matchLabels")
    refute_equal labels, render(release: "payments").dig("Service", "spec", "selector")
  end

  def test_custom_http_contract
    objects = render("--set", "port=9090,health.livenessPath=/alive,health.readinessPath=/ready",
                     "--set-string", "env.FEATURE=true")
    container = objects.dig("Deployment", "spec", "template", "spec", "containers", 0)
    assert_equal [{"name" => "FEATURE", "value" => "true"}], container.fetch("env")
    assert_equal 9090, container.dig("ports", 0, "containerPort")
    port = container.dig("ports", 0, "name")
    assert_equal port, objects.dig("Service", "spec", "ports", 0, "targetPort")
    %w[startupProbe livenessProbe readinessProbe].each do |probe|
      assert_equal port, container.dig(probe, "httpGet", "port")
      assert_equal probe == "readinessProbe" ? "/ready" : "/alive", container.dig(probe, "httpGet", "path")
    end
  end

  def test_digest_wins_over_tag
    digest = "sha256:" + "a" * 64
    objects = render("--set", "image.repository=registry.local:5000/api,image.digest=#{digest}")
    assert_equal "registry.local:5000/api@#{digest}",
                 objects.dig("Deployment", "spec", "template", "spec", "containers", 0, "image")
  end

  def test_runtime_permissions
    pod = render.dig("Deployment", "spec", "template", "spec")
    assert_equal false, pod.fetch("automountServiceAccountToken")
    assert_equal true, pod.dig("securityContext", "runAsNonRoot")
    assert_equal "RuntimeDefault", pod.dig("securityContext", "seccompProfile", "type")
    security = pod.dig("containers", 0, "securityContext")
    assert_equal false, security.fetch("allowPrivilegeEscalation")
    assert_equal true, security.fetch("readOnlyRootFilesystem")
    assert_equal ["ALL"], security.dig("capabilities", "drop")
  end

  def test_rejects_bad_service_name
    _, error, status = template(release: "sales.api")
    refute status.success?
    assert_includes error, "without dots"
  end

  {
    "replicas=1" => "below the replica floor (1)",
    "autoscaling.enabled=true,pdb.minAvailable=2,replicas=8" => "below the replica floor (2)",
    "autoscaling.enabled=true,autoscaling.maxReplicas=1" => "cannot exceed autoscaling.maxReplicas",
    "resources.memoryRequestMi=256" => "cannot exceed resources.memoryLimitMi",
    "resources.cpuRequestMillis=0" => "cpuRequestMillis",
    "image.tag=latest" => "replace image.tag=latest",
    "image.digest=sha256:abcd" => "digest",
    "port=80" => "port",
    "env.FLAG=true" => "FLAG",
    "health.livenessPath=missing-slash" => "livenessPath",
    "repilcas=4" => "repilcas"
  }.each do |values, reason|
    define_method("test_reject_#{values.tr('.,=', '___')}") do
      _, error, status = template("--set", values)
      refute status.success?, values
      assert_includes error, reason
    end
  end
end
