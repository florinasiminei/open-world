#pragma once

#include <cmath>
#include <cstddef>
#include <cstdint>
#include <stdexcept>
#include <utility>
#include <vector>

namespace openglobe::world {

class RoadNetwork {
public:
    struct Link {
        double length_m;
        std::vector<std::uint32_t> successors;
    };

    explicit RoadNetwork(std::vector<Link> links) : links_(std::move(links)) {
        if (links_.empty()) throw std::invalid_argument("Road network has no links");
        for (const auto& link:links_) {
            if (!std::isfinite(link.length_m) || link.length_m<=0.0)
                throw std::invalid_argument("Invalid road link length");
            for (const auto next:link.successors)
                if (next>=links_.size()) throw std::invalid_argument("Invalid successor link");
        }
    }

    [[nodiscard]] std::size_t size() const { return links_.size(); }
    [[nodiscard]] const Link& at(std::uint32_t id) const { return links_.at(id); }

    // Continuous movement across junctions, reporting each completed transition.
    // The chooser is injected so traffic and NPCs can use different policies.
    template <class ChooseNext,class Arrive>
    void advance(std::uint32_t& current,double& progress_m,double distance_m,
                 ChooseNext choose_next,Arrive arrive) const {
        const double destination=progress_m+distance_m;
        if (current>=links_.size() || !std::isfinite(destination) || progress_m<0.0 || distance_m<0.0)
            throw std::invalid_argument("Invalid road movement");
        progress_m=destination;
        while (progress_m>=links_[current].length_m) {
            const auto& link=links_[current];
            if (link.successors.empty()) {
                progress_m=link.length_m;
                return;
            }
            progress_m-=link.length_m;
            current=link.successors.at(choose_next(link.successors.size()));
            arrive(current);
        }
    }

private:
    std::vector<Link> links_;
};

}
