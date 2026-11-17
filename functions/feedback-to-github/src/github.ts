import { FeedbackFailure, type GitHubIssueRequest, type GitHubIssueResult, type GitHubIssues } from "./feedback.js";

export function createGitHubClient(fetchImpl: typeof fetch): GitHubIssues {
  return {
    async createIssue(request: GitHubIssueRequest): Promise<GitHubIssueResult> {
      if (request.labels.includes("claude")) throw new FeedbackFailure("invalid");
      const response = await fetchImpl(`https://api.github.com/repos/${request.repo}/issues`, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${request.token}`,
          Accept: "application/vnd.github+json",
          "Content-Type": "application/json",
          "User-Agent": "kraigkit-feedback",
          "X-GitHub-Api-Version": "2022-11-28",
        },
        body: JSON.stringify({
          title: request.title,
          body: request.body,
          labels: request.labels,
        }),
      });
      if (!response.ok) throw new FeedbackFailure("github");
      const payload = (await response.json()) as { number?: unknown; html_url?: unknown };
      if (typeof payload.number !== "number" || typeof payload.html_url !== "string") {
        throw new FeedbackFailure("github");
      }
      return { number: payload.number, url: payload.html_url };
    },
  };
}
