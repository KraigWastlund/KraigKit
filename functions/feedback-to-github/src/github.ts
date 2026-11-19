import { FeedbackFailure, type GitHubIssueRequest, type GitHubIssueResult, type GitHubIssues } from "./feedback.js";

export interface GitHubPostResult {
  status: number
  number?: number
  url?: string
  /** True when GitHub rejected the request because a label is missing. The body is not kept. */
  missingLabel: boolean
}

export async function postGitHubIssue(fetchImpl: typeof fetch, request: GitHubIssueRequest): Promise<GitHubPostResult> {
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
  const text = await response.text();
  const missingLabel = response.status === 422 && /label/i.test(text);
  let number: number | undefined;
  let url: string | undefined;
  if (response.ok) {
    try {
      const payload = JSON.parse(text) as { number?: unknown; html_url?: unknown };
      if (typeof payload.number === "number") number = payload.number;
      if (typeof payload.html_url === "string") url = payload.html_url;
    } catch {
      number = undefined;
    }
  }
  return { status: response.status, number, url, missingLabel };
}

export function createGitHubClient(fetchImpl: typeof fetch): GitHubIssues {
  return {
    async createIssue(request: GitHubIssueRequest): Promise<GitHubIssueResult> {
      const posted = await postGitHubIssue(fetchImpl, request);
      if (posted.number === undefined || posted.url === undefined) throw new FeedbackFailure("github");
      return { number: posted.number, url: posted.url };
    },
  };
}
