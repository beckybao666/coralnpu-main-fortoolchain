"""Maven dependencies required by the portable Chisel generator."""

load(
    "@io_bazel_rules_scala//scala:scala_cross_version.bzl",
    "default_maven_server_urls",
)
load(
    "@io_bazel_rules_scala//scala:scala_maven_import_external.bzl",
    "scala_maven_import_external",
)

def _scala_dep(name, artifact, sha256):
    scala_maven_import_external(
        name = name,
        artifact = artifact,
        artifact_sha256 = sha256,
        server_urls = default_maven_server_urls(),
        licenses = ["notice"],
    )

def chisel_maven_deps():
    _scala_dep(
        "org_scala_lang_scala_reflect",
        "org.scala-lang:scala-reflect:2.13.11",
        "6a46ed9b333857e8b5ea668bb254ed8e47dacd1116bf53ade9467aa4ae8f1818",
    )
    _scala_dep(
        "com_thoughtworks_paranamer",
        "com.thoughtworks.paranamer:paranamer:2.8",
        "688cb118a6021d819138e855208c956031688be4b47a24bb615becc63acedf07",
    )
    _scala_dep(
        "org_json4s_json4s_ast",
        "org.json4s:json4s-ast_2.13:4.0.6",
        "c9fa3c4799615ebf299f616e4817efd16dcff341e1ee04e51e741d8add68bb43",
    )
    _scala_dep(
        "org_json4s_json4s_scalap",
        "org.json4s:json4s-scalap_2.13:4.0.6",
        "4ff2f359e2a6595d7b709ca1de43ed6da8c2cf67fe8b78f334e10f27c21c4361",
    )
    _scala_dep(
        "org_json4s_json4s_core",
        "org.json4s:json4s-core_2.13:4.0.6",
        "7f7a6b7802a05d75a7612d0f5c54832bd473a7c60118192713f45d80d1d51e71",
    )
    _scala_dep(
        "org_json4s_json4s_native",
        "org.json4s:json4s-native_2.13:4.0.6",
        "f7089df299f43c6f76cfa2876d3a9cf9fd4d983e952f6ecfe11ed4b5f129e0c6",
    )
    _scala_dep(
        "org_apache_commons_commons_lang3",
        "org.apache.commons:commons-lang3:3.11",
        "4ee380259c068d1dbe9e84ab52186f2acd65de067ec09beff731fca1697fdb16",
    )
    _scala_dep(
        "org_apache_commons_commons_text",
        "org.apache.commons:commons-text:1.10.0",
        "770cd903fa7b604d1f7ef7ba17f84108667294b2b478be8ed1af3bffb4ae0018",
    )
    _scala_dep(
        "com_github_scopt",
        "com.github.scopt:scopt_2.13:3.7.1",
        "6592cd15368f6e26d1d73f81ed5bc93cf0dea713b8b2936a8f2f0edd3b392820",
    )
    _scala_dep(
        "net_jcazevedo_moultingyaml",
        "net.jcazevedo:moultingyaml_2.13:0.4.2",
        "a304da2389f760f1a36513d8b10ba546d50243cf0b94415ea2a76906114d7197",
    )
    _scala_dep(
        "io_github_alexarchambault_data_class",
        "io.github.alexarchambault:data-class_2.13:0.2.5",
        "debdf4eca3430173c5af8300276e194437b2c6c6608aca3a285fd3d98be54ce7",
    )
    _scala_dep(
        "com_lihaoyi_os_lib",
        "com.lihaoyi:os-lib_2.13:0.8.1",
        "5036c31a889a702a107f30124efb5fd8ca462818723db001e96494c4360ff96f",
    )
    _scala_dep(
        "com_lihaoyi_geny",
        "com.lihaoyi:geny_2.13:0.7.1",
        "fc01dab696f7b84ba5ac28bbf2e60d8bcbd9ab96717e50fdbeb4e8acf3452a56",
    )
    _scala_dep(
        "com_lihaoyi_upickle",
        "com.lihaoyi:upickle_2.13:2.0.0",
        "e372ec234360a794eca87124a52a7bfbea4c13556ba3c5eada5243733b6bb77f",
    )
    _scala_dep(
        "org_chipsalliance_chisel",
        "org.chipsalliance:chisel_2.13:7.0.0-RC1",
        "2d807710cd655b4a9adfeb5211f1b288558e09707d912817d320a16ecae5630b",
    )
    _scala_dep(
        "org_chipsalliance_chisel_plugin",
        "org.chipsalliance:chisel-plugin_2.13.6:7.0.0-RC1",
        "f8ba4dea4cfcd28927bff4249758d690a85e3c59abf05c1b0105b2e7c692606a",
    )
    _scala_dep(
        "org_chipsalliance_firtool_resolver",
        "org.chipsalliance:firtool-resolver_2.13:2.0.0",
        "dab7354296f5b39de45c5b300fba33061ee70b9cae6f8994ad1ce00afa9a6f3d",
    )
    _scala_dep(
        "com_outr_moduload",
        "com.outr:moduload_2.13:1.1.7",
        "53bdf91631e018b2cbb3a96151d34576d8c7551288a398444fc4ce6e1fbdbea1",
    )
    _scala_dep(
        "com_outr_scribe",
        "com.outr:scribe_2.13:3.15.2",
        "d65a5e43cb562ea93f32663f0512e21bc6f4118467003c1c146016e456784898",
    )
