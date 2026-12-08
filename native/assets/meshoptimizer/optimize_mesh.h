#pragma once
#include <meshoptimizer.h>
#include <iostream>
#include <stdexcept>
#include <vector>

namespace openglobe::assets {
template<class Vertex>
void optimize(std::vector<Vertex>& vertices, std::vector<unsigned int>& indices, const char* name) {
    const auto before=meshopt_analyzeVertexCache(indices.data(),indices.size(),vertices.size(),16,0,0);
    auto reorder=indices;
    meshopt_optimizeVertexCache(reorder.data(),indices.data(),indices.size(),vertices.size());
    std::vector<Vertex> output(vertices.size());
    const size_t count=meshopt_optimizeVertexFetch(output.data(),reorder.data(),reorder.size(),
                                                 vertices.data(),vertices.size(),sizeof(Vertex));
    for (size_t i=0;i<reorder.size();++i)
        if (reorder[i]>=count) throw std::runtime_error("meshoptimizer emitted an invalid index");
    const auto after=meshopt_analyzeVertexCache(reorder.data(),reorder.size(),count,16,0,0);
    output.resize(count);
    vertices.swap(output);
    indices.swap(reorder);
    std::cout << name << " meshoptimizer ACMR " << before.acmr << " -> " << after.acmr
              << ", vertices " << vertices.size() << '\n';
}
}
