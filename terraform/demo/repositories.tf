# Stands in for the GitHub API object. Changing a repository's settings updates
# this resource in place (~ in the plan).
resource "terraform_data" "repository" {
  for_each = var.repositories

  input = {
    name        = each.key
    description = each.value.description
    visibility  = each.value.visibility
    topics      = each.value.topics
  }
}

# Something you can look at: one JSON file per repository under .fake-github/.
# Every local_file attribute forces a new resource, so a change here shows up as
# a replacement (-/+) rather than an in-place update.
resource "local_file" "repository" {
  for_each = terraform_data.repository

  filename = "${path.module}/.fake-github/${var.owner}/${each.key}.json"
  content  = jsonencode(each.value.output)
}

output "repository_urls" {
  value = { for name in keys(var.repositories) : name => "https://github.com/${var.owner}/${name}" }
}
