"""FinCorp architecture diagram, drawn with the official AWS icons.

Renders docs/diagrams/architecture.png. Needs Graphviz (`dot` on PATH) and the
`diagrams` package. From the repo root:

    uv run --no-project --python 3.12 --with diagrams python docs/diagrams/architecture.py

Keep it in step with the Terraform: one node per real resource, labels taken
from the module defaults.
"""

from pathlib import Path

from diagrams import Cluster, Diagram, Edge
from diagrams.aws.compute import ECR
from diagrams.aws.database import RDSPostgresqlInstance
from diagrams.aws.devtools import Codeartifact, Codebuild, Codepipeline
from diagrams.aws.management import CloudwatchLogs
from diagrams.aws.security import SecretsManager
from diagrams.aws.storage import Backup, SimpleStorageServiceS3Bucket
from diagrams.onprem.client import User
from diagrams.onprem.security import Trivy
from diagrams.onprem.vcs import Github
from diagrams.programming.language import Nodejs, Python

OUT = Path(__file__).with_name("architecture")

graph_attr = {
    "fontsize": "22",
    "fontname": "Helvetica",
    "pad": "0.6",
    "nodesep": "0.7",
    "ranksep": "1.0",
    "splines": "spline",
    "labelloc": "t",
}
cluster_attr = {"fontsize": "14", "fontname": "Helvetica-Bold", "margin": "18"}
node_attr = {"fontsize": "12", "fontname": "Helvetica"}

PRIMARY = {**cluster_attr, "bgcolor": "#EEF5FB", "pencolor": "#147EBA"}
DR = {**cluster_attr, "bgcolor": "#FDF3EC", "pencolor": "#D86613"}
VPC = {**cluster_attr, "bgcolor": "#F2F9EE", "pencolor": "#7AA116", "style": "dashed"}
PIPE = {**cluster_attr, "bgcolor": "#FFFFFF", "pencolor": "#8C4FFF"}
PUBLIC = {**cluster_attr, "bgcolor": "#F7F7F7", "pencolor": "#999999"}

GATE = "#C7131F"   # vulnerability gates
DATA = "#147EBA"   # backup and copy
DRILL = "#D86613"  # DR drill only

with Diagram(
    "FinCorp: immutable artifact pipeline and cross-region DR",
    filename=str(OUT),
    outformat="png",
    direction="LR",
    show=False,
    graph_attr=graph_attr,
    node_attr=node_attr,
):
    developer = User("Developer")
    repo = Github("GitHub\nhimbaza-ed/finCorp-lab")

    with Cluster("Public registries", graph_attr=PUBLIC):
        npm = Nodejs("npm")
        pypi = Python("PyPI")

    with Cluster("AWS account: shared sandbox, every resource tagged Project + CostCenter"):

        with Cluster("us-east-1 (primary)", graph_attr=PRIMARY):

            with Cluster("Artifact pipeline", graph_attr=PIPE):
                pipeline = Codepipeline("CodePipeline (V2)\nsource: CodeStar connection")
                build = Codebuild("CodeBuild\nbuildspec.yml")
                gate1 = Trivy("Gate 1: Trivy\nHIGH/CRITICAL fails build\n(before push)")
                registry = ECR("ECR\nimmutable tags\n(tag = commit ID)\nscan on push = Gate 2")
                artifact = Codeartifact("CodeArtifact\nrepository\n+ npm-store, pypi-store")
                artifacts = SimpleStorageServiceS3Bucket("Artifact bucket\nencrypted, versioned")
                logs = CloudwatchLogs("Build logs\n(gate results)")

            with Cluster("VPC 10.40.0.0/16: two private subnets, no IGW, no NAT", graph_attr=VPC):
                primary_db = RDSPostgresqlInstance(
                    "RDS PostgreSQL (primary)\nencrypted, not public\ntag Backup=fincorp-lab-daily-dr"
                )

            secret = SecretsManager("Secrets Manager\nmaster password")
            backup = Backup("AWS Backup\ndaily 03:00 UTC\nprimary vault")

        with Cluster("us-west-2 (DR)", graph_attr=DR):
            dr_vault = Backup("DR backup vault\n(cross-region copies)")

            with Cluster(
                "VPC 10.41.0.0/16: two private subnets, no IGW, no NAT\npre-built DB subnet group + security group",
                graph_attr=VPC,
            ):
                restored_db = RDSPostgresqlInstance("RDS (restored)\ncreated by the DR drill\nRTO target < 30 min")

    # Supply chain
    developer >> Edge(label="git push") >> repo
    repo >> Edge(label="commit") >> pipeline
    pipeline >> build
    pipeline >> Edge(style="dotted") >> artifacts
    build >> Edge(label="pip install\n(15-min token)") >> artifact
    artifact >> Edge(label="cache misses", style="dashed") >> npm
    artifact >> Edge(style="dashed") >> pypi
    build >> Edge(label="docker build, scan", color=GATE) >> gate1
    gate1 >> Edge(label="push only if clean", color=GATE) >> registry
    build >> Edge(style="dotted") >> logs

    # Disaster recovery
    backup >> Edge(label="backs up by tag", color=DATA) >> primary_db
    primary_db >> Edge(style="dotted") >> secret
    backup >> Edge(label="cross-region copy", color=DATA, style="bold") >> dr_vault
    dr_vault >> Edge(label="restore (drill)", color=DRILL, style="dashed") >> restored_db
