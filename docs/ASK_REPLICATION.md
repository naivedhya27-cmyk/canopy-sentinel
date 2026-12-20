# Ask tab: a pre-registered replication of the Adaption AI writer's gain

Written on 20 Dec 2026, before either writer answered any of the questions below. The commit that adds this file and the questions freezes both.

## Why

On the answer bank's 34 questions (R/cs_askeval.R, R/cs_askcompare.R, 20 Dec 2026), Adaption AI's gemma-4-31b-it kept more of the recorded answers' numbers than the local model: 0.695 against 0.600, a mean gain of +0.095 with a 95% interval of -0.069 to +0.244 (sign-flip p 0.25). The interval crosses 0, so that gain is not yet beyond chance.

## Questions

docs/ask_replication_questions.csv holds 34 new wordings, one for each record of app/ask/qa_bank.csv, each as broad as the bank's own question and written from the records alone. Its column record names the record whose answer is the gold. The records the writers draw on stay the app's bank. Three records (J1, J20 and R1) hold no number the scorer counts, or only the 5 of MD5, exactly as in the first run, so they are scored the same way.

## Writers

The local model that R/cs_askeval.R picks on the build laptop, and Adaption AI's gemma-4-31b-it through its Responses API. Both get the same three closest records, the same system prompt and the same number check as the app.

## Runs

One run for each writer:

    Rscript R/cs_askeval.R who=local questions=docs/ask_replication_questions.csv tag=rep1
    Rscript R/cs_askeval.R who=adaption questions=docs/ask_replication_questions.csv tag=rep1

A question that ends in an error for either writer is left out of both sides, as R/cs_askcompare.R already does.

## Primary outcome and analysis

For each question: the share of the gold record's numbers that the answer keeps. The analysis is

    Rscript R/cs_askcompare.R a=local_rep1 b=adaption_rep1

with its defaults (10,000 resamples, seed 2026): the mean paired difference, Adaption minus local, its bootstrap 95% interval and the sign-flip p.

## Decision

The gain counts as replicated only when the interval's lower end is above 0. Otherwise it is reported as not replicated, whatever the point estimate, and both runs stay in logs/.

## Secondary, reported and not used for the decision

The share of answers that keep every number, the questions each writer does better on, and the median seconds per answer.
